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

// The head by inertia (Settings::inertia), in its own numbers: how far it goes for a push of one G, and how long it
// takes. They can be set while the game runs (neck_tune in config.lua), so that it can be dialled in without a restart.
struct Tune {
    float swing = 0.07f;   // seconds the head's heading is behind the car's: the look for a nose turning 1 rad/s, rad
    float hold = 0.3f;     // the share of that look kept while the car goes on turning (the rest comes back over REST)
    float rest = 0.8f;     // seconds
    float lean = 0.015f;   // metres sideways for one G across
    float tilt = 0.017f;   // radians the view tilts with it (1 degree)
    // (braking, power and bumps: next to nothing. His word, Jan 2: "I don't really want a lot of vertical inertia. More
    // of like horizontal left and right. And not really forward and backwards from braking either". They were 0.025,
    // 0.012, 0.017 and 0.015)
    float brake = 0.004f;  // metres forward for one G of braking
    float power = 0.002f;  // metres back for one G of pulling away
    float nod = 0.002f;    // radians down for one G of braking; half of it up under power
    float bob = 0.002f;    // metres down for the first G from below (less for each one after)
    float neck = 0.07f;    // seconds: how slowly the neck gives, twice over
    float spring = 0.09f;  // the same for the bob
    // A slow car has no weight to throw a head with, however quickly it turns on the spot (his word, Jan 2: "there's no
    // inertia, but it still turns the head. Even mostly feels at low speed"). In his recording the view went 8 degrees
    // to one side and 8 to the other within a second at 17 to 33 km/h, and stayed 30 round at 13 to 18 after a slide.
    float slow = 12 / 3.6f;  // m/s: up to here the head doesn't turn,
    float full = 50 / 3.6f;  // and from here it turns in full (his "Velocity full speed": 50 km/h)
    float look = 10;         // per cent of the way the look into a slide goes each sixtieth (his "Velocity filtering speed")
};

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
    // Ours: how softly the head goes about all of it (his word, Dec 31: "In person car neckfx can use some smoothing").
    // 0 is NeckFX's own, to the last bit as it was. His recording of a gravel stage, followed frame by frame, showed
    // what that does in this game: the look jerks, by up to 34 pixels in one frame at a jolt, where the game's own
    // movement of the view in the same picture is even. Three things were behind it, and from 0 to 1 they go:
    //  - the bend the road look turns into was worked out from the car's push on that one frame, which a rut or a
    //    bank throws about (Ride, below): it is read from the nose's turning, which nothing throws about, and a
    //    jolt is no bend;
    //  - a look went a share of the way to where it should be on each frame, so its speed jumped whenever that place
    //    did: the share is taken in two halves, one after the other (soft, below), which is there as soon and starts
    //    and stops without a jerk;
    //  - at walking pace the head's movement was cut off in one frame: it runs out.
    // Past 1, up to 2: softer still, and slower with it.
    float smooth = 1;
    // Ours: the head as a weight on a neck (his word, Dec 31: "I don't really want it to turn into the bend. I just
    // want it to be like an inertia based on how hard it's being swing, and not if there's just a road coming up").
    // A share of its full movement; 0: none of it, and NeckFX's own body movement instead. What it does:
    //  - the car turns and the head comes round after it: the view's heading in the world is the car's a moment ago
    //    (Tune::swing), so however sharply the nose is thrown round, the world doesn't jerk past, the car turns
    //    under the head. The harder it is swung the further behind the head is. Most of that comes back while the
    //    car goes on turning, so in a long bend the view is ahead again;
    //  - a push from the side leaves the head behind, leaning out and tilted; braking brings it forward and down,
    //    power back and up; a knock from below presses it down. All of it through a neck that gives slowly, twice
    //    over, so nothing of the head starts or stops at once.
    // lean, tilt, push and bumps above are its shares of these. It never looks at the road.
    float inertia = 0;
    // Ours: the look into a slide the way his own Neck FX settings in Assetto Corsa have it (his word, Jan 2, with a
    // picture of them: "this is my neck effect settings ... which were great. See if we can ... implement that into our
    // in-cam inertia camera"). "Velocity: 120%": the head looks along the nose and VELOCITY times the way the car goes,
    // added up, so 1 is half-way between the two and more is nearer to the way it goes. (What the per cent are of isn't
    // written down anywhere; the sum is what their range, up to 250, makes sense as.) There is no dead zone and no
    // grip in it. Under 0: not said, and slideLook above is the look.
    float velocity = -1;
    Tune tune;
};

// The car this frame. "Side" is the car's right (either side would do, as long as it is the same one throughout).
struct Car {
    float dt = 0;                            // the frame's length on the game's clock, seconds
    float side = 0, speed = 0;               // m/s: sideways, and in all
    float ahead = 0;                         // m/s along the nose, under 0 backing up
    float gSide = 0, gUp = 0, gForward = 0;  // acceleration in G
    float roadSide = 0, roadForward = 0;     // which way the road is 20 m on (a unit vector); 0, 0 = no road known
    float steer = 0;                         // the front wheels' angle, radians, + towards the side
    float tyreSide = 0, tyreSpeed = 0;       // the front wheel over the ground, m/s: across its own rolling direction, in all
    bool teleported = false;
    float lookMix = 1;                       // 0 while the player looks round himself
    float turn = 0;                          // the nose's turning, radians a second, + towards the side (for the inertia)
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
        // The same stage in two halves: MID goes to where the look should be and the look goes to MID. With each half
        // taking kHalf of the one stage's time the look is half-way at the same moment as NeckFX's, sets off slower
        // and is all the way there sooner; its speed no longer jumps when the place it goes to does. Below 1 the
        // first half is the shorter one (at 0 there is none: NeckFX's own stage, bit for bit); past 1 both are longer.
        const float soften = std::clamp(s.smooth, 0.f, 2.f), part = std::min(soften, 1.f);
        const float first = kHalf * part, second = 1.f - (1.f - kHalf) * part;
        const float longer = 1.f + kLonger * std::max(soften - 1.f, 0.f);
        const auto soft = [&](float& mid, float& v, float to, float keep, float pace = 1.f) {
            if (!(soften > 0)) {
                mid = to, ease(v, to, keep, pace);
                return;
            }
            // (on a long frame of a quick look the two halves would together go further than the one stage did: the
            // second then takes only what brings the two to the one stage's share, so no frame goes further than before)
            const float share = std::clamp((1.f - keep) * pace * sixtieths / longer, 0.f, 1.f);
            const float a = std::clamp(share / first, 0.f, 1.f), b = std::min(std::clamp(share / second, 0.f, 1.f), share / a);
            mid += (to - mid) * a;
            v += (mid - v) * b;
        };

        // The slide: the head turns to where the car is going once it goes sideways enough. "Grip" is 1 while driving
        // and runs out over 2 s of sliding (4 s back); it takes away the first 0.2 of the slide and hands the steering
        // look over to the slide look.
        // By inertia the head turns less the slower the car is (Tune::slow), and only for a slide: a car that rolls
        // round a tight corner turns about its back wheels, so its middle goes sideways with no tyre slipping. Of the
        // two, the middle's way and the back wheels', the smaller one counts, and neither when they go apart. In a
        // slide the back is the one that is further out, so that look is the same as it was.
        float side = c.side;
        pace_ = 1;
        const bool own = s.inertia > 0 || s.velocity >= 0;
        if (own) {
            const float x = std::clamp((c.speed - s.tune.slow) / std::max(s.tune.full - s.tune.slow, 0.1f), 0.f, 1.f);
            pace_ = x * x * (3 - 2 * x);
            const float back = c.side - c.turn * kBack;
            side = back * c.side <= 0 ? 0.f : std::fabs(back) < std::fabs(c.side) ? back : c.side;
            side *= pace_;
        }
        const float slide = side / std::max(3.f, c.speed);
        const float size = std::fabs(slide) * s.slideLook;
        grip_ = std::clamp(grip_ + (size > 0.2f ? -c.dt / 2 : c.dt / 4), 0.f, 1.f);
        ease(quick_, size / 2, 0.99f);
        soft(slideAim_, slideTurn_, std::copysign(std::max(size - 0.2f * s.slideFrom * grip_, 0.f), slide),
             0.964f + quick_ / 50, s.slideSpeed);
        // His look: where the nose and the way the car goes add up to, never further than kMostLook round, and none of it
        // in a car that rolls backwards (from 143 degrees off the nose it is let go, as Neck FX's hidden thresholds have it)
        if (s.velocity >= 0) {
            const float v = std::max(3.f, c.speed), to = std::clamp(side / v, -1.f, 1.f), along = std::clamp(c.ahead / v, -1.f, 1.f);
            const float back = std::clamp((along + 0.99f) / 0.19f, 0.f, 1.f);
            const float angle = std::atan2(s.velocity * to, std::max(1 + s.velocity * along, 0.2f));
            soft(lookAim_, lookTurn_, kMostLook * std::tanh(angle / kMostLook) * back,
                 1 - std::clamp(s.tune.look, 0.f, 100.f) / 100);
        }
        const float grip2 = grip_ * grip_;

        // The steering: twice the wheels' angle past a small dead zone, from 1 m/s up to full at 11; less with the front tyre slipping.
        float steer = 2 * c.steer * std::clamp(c.speed / 10 - 0.1f, 0.f, 1.f);
        steer = std::copysign(std::max(std::fabs(steer) - 0.05f, 0.f), steer);
        const float slip = std::fabs(c.tyreSide) / (1 + c.tyreSpeed);
        soft(steerMid_, steerAim_, steer / (1 + slip), 0.97f, s.steerSpeed);
        const float away = std::fabs(steerWas_ - steer);
        steerWas_ = steerAim_;
        ease(steerTurn_, steerAim_ * grip2, 0.85f - std::min(away * std::sqrt(away) * 0.15f, 0.15f), s.steerSpeed);

        // The road: towards where it is 20 m on, from the same speeds as the steering, given up in a slide.
        ease(roadBlend_, std::sqrt(std::clamp(c.roadForward, 0.f, 1.f)), 0.99f);
        soft(roadAim_, roadTurn_, c.roadSide * grip2 * std::clamp(c.speed / 10 - 0.1f, 0.f, 1.f) * s.roadLook * roadBlend_,
             0.95f, s.roadSpeed);

        const float turn = (s.velocity >= 0 ? std::tan(lookTurn_) : slideTurn_) + roadTurn_ + steerTurn_ * s.steerLook;

        // The body: the head is left behind by the push, then catches up. Slower than 3 m/s NeckFX has no body
        // movement at all and cuts what there is in one frame: seen at every stop, with the head still forward from
        // the braking. Softened, the push is simply no longer heard down there, and the movement runs out by itself.
        const bool crawling = soften > 0 && c.speed < 3 && !c.teleported;
        const float gForward = crawling ? 0 : c.gForward, gSide = crawling ? 0 : c.gSide, gUp = crawling ? 0 : c.gUp;
        ease(pushZ_, -gForward, 0.96f);
        ease(headZ_, pushZ_, 0.98f);
        ease(moveZ_, std::clamp((pushZ_ - headZ_) * 0.02f / (1 + std::fabs(turn)), -0.02f, 0.2f), 0.9f);
        ease(headZ_, 0, 0.99f);

        ease(pushX_, -gSide, 0.96f);
        ease(headX_, pushX_, 0.98f);
        ease(moveX_, (pushX_ - headX_) * 0.01f / (2 - grip2 + std::fabs(turn)), 0.9f);
        ease(headX_, 0, 0.99f);

        soft(bobAim_, pushY_, std::copysign((std::sqrt(std::fabs(gUp) + 1) - 1) * 0.02f, gUp), 0.952f);
        ease(headY_, pushY_, 0.98f);
        const float bob = std::clamp(pushY_, -0.01f, 0.01f) / (1 + headY_ * 2);
        ease(headY_, 0, 0.99f);

        if (c.teleported || (c.speed < 3 && !crawling))
            pushX_ = pushY_ = pushZ_ = headX_ = headZ_ = moveX_ = moveZ_ = bobAim_ = 0;

        look_ = turn, swing_ = 0;
        Lean l;
        l.moveUp = s.seatUp, l.moveForward = s.seatForward;
        if (own) sway(c, s, soften > 1 ? longer : 0.5f + 0.5f * soften);
        // A camera fixed to the car (the hood, the bumper, a boat's bow) is just that (his word, Dec 31: "It should
        // just be a fixed cam so that when you turn, it doesn't swing left or right"). Before, it still looked.
        if (s.rigid) return l;
        if (own) {
            const float k = std::min(s.inertia, 2.f);
            swing_ = std::tan(yaw_) * k;
            l.lookSide = (turn + swing_) * c.lookMix;
            l.lookUp = (nod_ * s.push - bobbed_ * s.bumps / 3) * k;
            l.tiltSide = tilted_ * s.tilt * k;
            l.moveSide = leaned_ * s.lean * k;
            l.moveUp += bobbed_ * s.bumps * k;
            l.moveForward += pushed_ * s.push * k;
            return l;
        }
        // (the shares are put on what comes out, not on the movement itself: at 1 it is NeckFX's to the last bit)
        const float mx = moveX_ * s.lean, mz = moveZ_ * s.push, b = bob * s.bumps;
        l.lookSide = (turn - mx / 2) * c.lookMix;
        l.lookUp = -mz / (2 + std::fabs(headZ_) * 2) - b / 3;
        l.tiltSide = mx * s.tilt;
        l.moveSide = mx;
        l.moveUp = b - (mz + std::fabs(mx)) * 0.1f + s.seatUp;
        l.moveForward = mz + s.seatForward;
        return l;
    }
    // For the log: the look that follows the slide (and the road, the wheels), and the look by inertia, as they
    // were on the last frame (onto the forward vector, before the player's own look is taken off).
    float look() const { return look_; }
    float swing() const { return swing_; }
    // How much of its turning the head does at this speed, 0 to 1 (by inertia: Tune::slow and full; else 1)
    float pace() const { return pace_; }
    void reset() { *this = Neck(); }

private:
    // The head by inertia, a frame on. SLACK: its times with the smoothing (half at none, 1 at 1, longer past it).
    void sway(const Car& c, const Settings& s, float slack) {
        const Tune& t = s.tune;
        if (c.teleported) {
            behind_ = behindRest_ = yaw_ = 0;
            sideIn_ = side_ = alongIn_ = along_ = upIn_ = up_ = 0;
            leaned_ = tilted_ = pushed_ = nod_ = bobbed_ = 0;
            return;
        }
        const auto lag = [&](float& v, float to, float seconds) {
            v += (to - v) * (1.f - std::exp(-c.dt / std::max(seconds * slack, 1e-3f)));
        };
        const auto within = [](float v, float most) { return most * std::tanh(v / most); };  // (no edge to run into)
        // The heading. The car turns away under the head by its turning times the frame, and the neck takes the
        // head a share of the way after it: worked out as it would go over the whole frame, so that it is the same
        // at any frame rate, and the view's heading in the world is the car's, eased, however the nose is thrown.
        // In a slow car the head just goes with it (pace_).
        const float go = pace_;
        const float swing = std::max(t.swing * slack, 1e-3f), left = std::exp(-c.dt / swing);
        behind_ = behind_ * left - go * c.turn * swing * (1 - left);
        lag(behindRest_, behind_, t.rest);
        yaw_ = within(behind_ - (1 - std::clamp(t.hold, 0.f, 1.f)) * behindRest_, kMostYaw);
        // The pushes, each through the neck twice
        lag(sideIn_, c.gSide, t.neck), lag(side_, sideIn_, t.neck);
        lag(alongIn_, c.gForward, t.neck), lag(along_, alongIn_, t.neck);
        lag(upIn_, c.gUp, t.spring), lag(up_, upIn_, t.spring);
        leaned_ = within(-t.lean * side_, 0.05f);
        tilted_ = within(-t.tilt * side_, 0.07f);
        const float braking = 0.5f - 0.5f * std::tanh(along_ * 3);  // 1 while braking, 0 under power, between at neither
        pushed_ = within(-along_ * (t.power + (t.brake - t.power) * braking), 0.06f);
        nod_ = within(along_ * t.nod * (0.5f + 0.5f * braking), 0.05f);
        bobbed_ = within(-std::copysign((std::sqrt(std::fabs(up_) + 1) - 1) * t.bob, up_), 0.02f);
    }

    // (two halves of the one stage's time get half-way when it does if each takes this share of it: the time at
    // which 1 - (1 + t) / e^t is a half, 1.678, against the one stage's 0.693; and how much longer both get from
    // smoothing 1 to 2)
    static constexpr float kHalf = 0.413f, kLonger = 0.75f;
    static constexpr float kBack = 1.35f;  // metres from a car's middle to its back axle
    static constexpr float kMostLook = 0.9f;  // radians
    float lookAim_ = 0, lookTurn_ = 0;
    float grip_ = 1, quick_ = 0, slideAim_ = 0, slideTurn_ = 0;
    float steerMid_ = 0, steerAim_ = 0, steerWas_ = 0, steerTurn_ = 0;
    float roadBlend_ = 0, roadAim_ = 0, roadTurn_ = 0;
    float pushX_ = 0, headX_ = 0, moveX_ = 0;
    float bobAim_ = 0, pushY_ = 0, headY_ = 0;
    float pushZ_ = 0, headZ_ = 0, moveZ_ = 0;
    // by inertia: how far the head's heading is behind the car's (radians, + to the side), that eased, the look they
    // make; the pushes in G as the head has them, and where it is for them
    static constexpr float kMostYaw = 0.35f;
    float behind_ = 0, behindRest_ = 0, yaw_ = 0;
    float sideIn_ = 0, side_ = 0, alongIn_ = 0, along_ = 0, upIn_ = 0, up_ = 0;
    float leaned_ = 0, tilted_ = 0, pushed_ = 0, nod_ = 0, bobbed_ = 0;
    float look_ = 0, swing_ = 0, pace_ = 0;
};

// The car on this frame, from how far it went since the frame before: what Neck::step is given. The game hands a
// plugin no speeds and no forces, so they are the difference of two places, and the push is the difference of two
// of those: right on the average and rough from frame to frame.
class Ride {
public:
    void start(Vec right) {
        *this = Ride();
        rightWas_ = right;
    }
    // MOVED: metres since the frame before, in the world. RIGHT, FORWARD, UP: the car's axes now. DT: the frame's
    // length, seconds. REACH: how many metres ahead the road look goes. SMOOTH: Settings::smooth.
    Car car(Vec moved, Vec right, Vec forward, Vec up, float dt, float reach, float smooth = 1) {
        Vec v{moved.x / dt, moved.y / dt, moved.z / dt};
        Car c;
        c.dt = dt;
        if (dot(v, v) > 200.f * 200.f) {  // no car goes 720 km/h: it was put somewhere else
            c.teleported = true, moving_ = false, nose_ = slip_ = bend_ = 0;
            v = {};
        } else {
            const Vec a = moving_ ? (v + v_ * -1.f) * (1.f / dt) : Vec{};
            const auto g = [](float ms2) { return std::clamp(ms2 / 9.81f, -6.f, 6.f); };
            c.side = dot(v, right), c.ahead = dot(v, forward), c.speed = std::sqrt(dot(v, v));
            c.gSide = g(dot(a, right)), c.gUp = g(dot(a, up)), c.gForward = g(dot(a, forward));
            const float ahead = dot(v, forward), turn = dot(forward, rightWas_) / dt;
            c.turn = std::clamp(turn, -10.f, 10.f);
            road(c, ahead, turn, reach, std::clamp(smooth, 0.f, 2.f));
            wheels(c, ahead, turn);
            moving_ = true;
        }
        v_ = v, rightWas_ = right;
        return c;
    }
    float bend() const { return bend_; }  // the push that bends the car's way, m/s2, as the road look has it

private:
    // The road ahead. GTA VI has no racing line to look along, so it is taken to be the bend the car is on now,
    // carried on for as far as NeckFX looks ahead. The bend is the push across the car's way over its speed squared.
    // Taken from the one frame (smoothing 0, as it was) that push is the roughest number there is: the difference
    // of two speeds that are each the difference of two places. The look hangs on it: at 20 km/h a twentieth of a G
    // turns the head by degrees, and a jolt of several G for two frames threw it round by 20 (seen in his recording).
    //
    // So the bend is put together from two things that are the same push, read another way. TURN is the nose's
    // turning, radians a second, + to the right.
    //  - The nose's turning times the speed. A car's way bends as its nose turns, and the nose's turning comes from
    //    two of its directions, not from four of its places: a blow to the body doesn't throw it about, and it is
    //    there the moment the car turns in. It is followed at once, only never faster than kSwift, which is quicker
    //    than a steering wheel is thrown over.
    //  - What is left: the car's way turning against its nose, as a slide sets in or ends. That is where the
    //    roughness is, and in a car that holds the road it is the small part, so it is read over the last kRoad
    //    metres of road (between kLeast and kMost seconds: slow, where a little push is a tight bend, it gets the
    //    longest). A push across the car's way past what tyres hold (kGrip), or a bend tighter than a car turns in
    //    (kTight), is a blow, not a bend: from there it counts for less, and from twice that for nothing.
    // In a bend held steady the two together are the same number as before, so the head looks as far into it.
    void road(Car& c, float ahead, float turn, float reach, float smooth) {
        const float v = std::hypot(c.side, ahead);
        if (v <= 1.5f) {
            nose_ = slip_ = bend_ = 0;
            return;
        }
        float curve = (c.gSide * ahead - c.gForward * c.side) * 9.81f / (v * v * v);  // 1 / the bend's radius
        const float across = (c.gSide * ahead - c.gForward * c.side) * 9.81f / v;    // the same as a push, m/s2
        if (smooth > 0) {
            const float limit = std::min(kGrip, v * v / kTight), most = kSwift * c.dt / smooth;
            nose_ += std::clamp(std::clamp(v * turn, -limit, limit) - nose_, -most, most);
            const float rest = across - v * turn;
            const float counts = std::clamp(2.f - std::fabs(rest) / limit, 0.f, 1.f);
            const float share = std::min(c.dt / (smooth * std::clamp(kRoad / v, kLeast, kMost)), 1.f) * counts;
            slip_ += std::clamp((std::clamp(rest, -limit, limit) - slip_) * share, -most, most);
            bend_ = std::clamp(nose_ + slip_, -limit, limit);
            curve = bend_ / (v * v);
        } else {
            nose_ = slip_ = 0, bend_ = std::clamp(across, -kGrip, kGrip);
        }
        const float way = std::atan2(c.side, ahead) + std::clamp(curve * reach / 2, -1.f, 1.f);
        c.roadSide = std::sin(way), c.roadForward = std::cos(way);
    }
    // The front wheels' angle, for the steering look: the way the front axle goes over the ground, which is where a
    // driver holds them, in a bend and against a slide. TURN: the nose's turning, radians a second, + to the right.
    static void wheels(Car& c, float ahead, float turn) {
        const float axle = 1.35f, lock = 0.663f;  // metres ahead of the car's middle; 38 degrees
        c.tyreSide = 0;  // (rolling, so not slipping)
        const float side = c.side + std::clamp(turn, -10.f, 10.f) * axle;
        const float angle = std::atan(side / std::max(std::fabs(ahead), 0.5f));
        c.steer = std::clamp(ahead < -0.5f ? -angle : angle, -lock, lock);
        c.tyreSpeed = std::hypot(side, ahead);
    }

    static constexpr float kGrip = 2.5f * 9.81f;   // m/s2
    static constexpr float kTight = 5;             // metres: the radius a car turns in at full lock
    static constexpr float kSwift = 8.f * 9.81f;   // m/s2 a second
    static constexpr float kRoad = 2.5f, kLeast = 0.07f, kMost = 0.4f;  // metres; seconds
    Vec v_, rightWas_;
    float nose_ = 0, slip_ = 0, bend_ = 0;
    bool moving_ = false;
};

// How unevenly a number moves, for the log: how much its speed changes from one frame to the next, less what it
// changed by the frame before (the third difference, on speeds so that a long frame isn't taken for a jerk), put
// as what that is over one frame: degrees a frame for a look in degrees. A smooth swing has next to none of it, a
// jerk has it in full, so it tells the two apart where the step itself can't.
class Uneven {
public:
    void add(double x, float dt) {
        if (!(dt > 0)) return;
        const float speed = n_ >= 1 ? float((x - x_) / dt) : 0;
        if (n_ >= 2) most_ = std::max(most_, std::fabs(speed - a_) * dt);
        if (n_ >= 3) {
            const double third = (double(speed) - 2.0 * a_ + b_) * dt;
            sum_ += third * third, counted_++;
        }
        b_ = a_, a_ = speed, x_ = x;
        if (n_ < 3) n_++;
    }
    void rest() { n_ = 0; }  // a break: the next numbers aren't held against those before it
    double sum() const { return sum_; }
    unsigned counted() const { return counted_; }
    float rough() const { return counted_ ? float(std::sqrt(sum_ / counted_)) : 0; }
    float most() const { return most_; }  // the biggest change of its step so far
    void forgetMost() { most_ = 0; }
    void forget() { *this = Uneven(); }

private:
    double x_ = 0, sum_ = 0;
    float a_ = 0, b_ = 0, most_ = 0;
    unsigned counted_ = 0;
    int n_ = 0;
};

// The lean put onto a camera. SIDE, UP and FORWARD are the car's; the camera's own three axes and place are changed.
inline void apply(const Lean& l, Vec side, Vec up, Vec forward, Vec& camRight, Vec& camForward, Vec& camUp, Vec& camPos) {
    camPos = camPos + side * l.moveSide + up * l.moveUp + forward * l.moveForward;
    camForward = unit(camForward + side * l.lookSide + up * l.lookUp);
    camRight = unit(cross(camForward, camUp + side * l.tiltSide));  // (right-handed axes, z up, as GTA VI has them)
    camUp = cross(camRight, camForward);
}

}  // namespace neckfx
