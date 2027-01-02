// The steering wheel's rule, and the two hands on it: plain sums, nothing of the game or of Windows (MIT licence).
// ViceSteer.cpp gives it the game's wheel and the driver's bones; steer/test/rule_test.cpp runs it without a game.
// The same file is in ViceSteering and in ViceUnleashed: change both.
//
// Rim       the angle the wheel is turned to. The game turns it 135 degrees each way in a car; a real one goes 450. So
//           the game's own angle is stretched, and the wheel turns as fast as a driver would turn it there: unhurried on
//           a road, quick to park, very quick to catch a slide, and by itself back to the middle.
// Hands     who holds the rim where. He turns the wheel hand over hand: a hand that holds it goes round with it, in sight
//           of him, and before it gets to the end of its reach the other one is back on the rim to pull on. And when he
//           shifts, the one on the lever's side goes down to it, moves it, and comes back.
// Arm       the driver's arms, so that his hands are there: the fingers round the rim, the hand in line with the forearm,
//           shoulder and elbow bent, the forearm's twist shared out.
//
// Places are in the driver's own axes: x to his right, y ahead, z up, metres. Angles are radians. The wheel's are
// clockwise as he sees it; a hand's place on the rim is counted clockwise from the top.
#pragma once

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>

namespace steerfx {

constexpr float kPi = 3.14159265f, kDeg = kPi / 180.f;

struct Vec {
    float x = 0, y = 0, z = 0;
};
inline Vec operator+(Vec a, Vec b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
inline Vec operator-(Vec a, Vec b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
inline Vec operator*(Vec a, float k) { return {a.x * k, a.y * k, a.z * k}; }
inline float dot(Vec a, Vec b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
inline Vec cross(Vec a, Vec b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
inline float length(Vec a) { return std::sqrt(dot(a, a)); }
inline bool finite(Vec a) { return std::isfinite(a.x) && std::isfinite(a.y) && std::isfinite(a.z); }
inline Vec unit(Vec a, Vec other = {0, 0, 1}) {
    const float n = length(a);
    return n > 1e-6f ? a * (1.f / n) : other;
}
inline Vec mix(Vec a, Vec b, float k) { return a + (b - a) * k; }

struct Quat {
    float x = 0, y = 0, z = 0, w = 1;
};
inline Quat operator*(Quat a, Quat b) {  // (b first, then a)
    return {a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y, a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
            a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w, a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z};
}
inline Quat conj(Quat q) { return {-q.x, -q.y, -q.z, q.w}; }
inline Quat unit(Quat q) {
    const float n = std::sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w);
    return n > 1e-6f ? Quat{q.x / n, q.y / n, q.z / n, q.w / n} : Quat{};
}
inline Vec turn(Quat q, Vec v) {
    const Vec u{q.x, q.y, q.z}, t = cross(u, v) * 2.f;
    return v + t * q.w + cross(u, t);
}
inline Quat about(Vec axis, float a) {
    const float s = std::sin(a * 0.5f);
    return {axis.x * s, axis.y * s, axis.z * s, std::cos(a * 0.5f)};
}
inline Quat arc(Vec a, Vec b) {  // the shortest turn from one way to another (both of length 1)
    const float d = dot(a, b);
    if (d < -0.99999f) return about(unit(cross(std::fabs(a.x) < 0.9f ? Vec{1, 0, 0} : Vec{0, 1, 0}, a)), kPi);
    const Vec c = cross(a, b);
    return unit(Quat{c.x, c.y, c.z, 1.f + d});
}
inline Quat mix(Quat a, Quat b, float k) {  // (along the shorter way)
    const float s = a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w < 0 ? -1.f : 1.f;
    return unit(Quat{a.x + (b.x * s - a.x) * k, a.y + (b.y * s - a.y) * k, a.z + (b.z * s - a.z) * k,
                     a.w + (b.w * s - a.w) * k});
}

struct Place {  // a bone: how it is turned and where it is
    Quat q;
    Vec t;
};
inline Place operator*(Place a, Place b) { return {a.q * b.q, a.t + turn(a.q, b.t)}; }
inline Place inverse(Place a) {
    const Quat c = conj(a.q);
    return {c, turn(c, a.t) * -1.f};
}
inline Place mix(Place a, Place b, float k) { return {mix(a.q, b.q, k), mix(a.t, b.t, k)}; }
inline float smooth(float x) { return x <= 0 ? 0 : x >= 1 ? 1 : x * x * (3 - 2 * x); }

// ---- the settings ---------------------------------------------------------------------------------------------------

// How the numbers were come by: people turn a wheel at up to 400 degrees a second in normal driving, 400 to 700 when they
// are quick about it and 700 to 1200 to catch a car (Blundell and Harty; NHTSA measured 1187 for half a second and 831
// for a whole one). One movement of the wheel takes 0.4 to 0.6 s however big it is, faster in the middle than at its
// ends (Markkula and others).
// A drifter filmed in his car (20 s of it, measured frame by frame): half of the time the wheel all but stands still, nine
// tenths of it goes slower than 270 degrees a second, and it is thrown across at 400 to 600. Real hands let it run through
// them then; on a screen that looks as if the wheel turned by itself, so here they turn it all the way, hand over hand.
struct Tune {
    float lock = 450 * kDeg;    // the wheel, each way: half of 900
    float calm = 300 * kDeg;    // how fast he turns it, a second: a little further,
    float brisk = 440 * kDeg;   // a long way, as in a hairpin or to park,
    float slide = 560 * kDeg;   // and to catch a slide
    float back = 440 * kDeg;    // and it runs back to the middle by itself, once the car rolls
    float quickness = 7.5f;      // how soon it is under way and there, 1/s (a movement takes about 5 of these)
    float grip = 1;             // 1: no more lock than the tyres have a use for at that speed. 0: always all of it
    float life = 1.2f * kDeg;   // the small corrections on a straight
    // The hands, as a driver's who has both on the wheel: on a straight at a quarter to eleven and a quarter past one. He holds
    // on for as long as the turn lets him. In a longer one they take turns, each at its own side: one pushes the rim up to the
    // top, the other takes it there and pulls it down. His arms cross only in a long quick turn, for a moment at the top
    float over = 125 * kDeg;    // a hand goes about this far up and over from the wheel's side (9 and 3 o'clock),
    float across = 150 * kDeg;  // and this far at the most
    float under = -13 * kDeg;   // this far down at its own side he can see it,
    float low = 72 * kDeg;      // and this far it goes at the most
    float takeOver = 90 * kDeg;  // letting go it takes the rim again at the furthest here: at the top,
    float beyond = 125 * kDeg;   // (reaching over the other arm, here)
    float takeUnder = -25 * kDeg;  // or here at its own side, this far down
    float change = 120 * kDeg;   // letting go once more is as bad as turning the wheel this far with no hand in sight on it
    float cross = 150 * kDeg;    // and so is reaching over the other arm
    float high = 40 * kDeg;    // and so is ending a turn with both of them low, and out of sight
    float step = 45 * kDeg;     // the rim goes this far while a hand is off it, if that takes him neither of these times:
    float move = 0.42f;         // how long that takes at the most, s
    float quick = 0.20f;        // and at the least, with the wheel spinning
    float lift = 0.05f;         // the hand comes off the rim by this much on the way, m
    float settle = 0.35f;       // the wheel (nearly) still for this long: a hand far from its place goes back to it, s
    float rest = 42 * kDeg;     // where the hands are on a straight, this far to each side of the top
    float steady = 8 * kDeg;    // in a slide the wheel stands still for less than this
    // The gear lever. Where its knob is from the wheel's middle, m: measured in the Elegy, in a picture from the driver's eyes
    float leverAhead = 0.035f, leverDown = 0.095f;
    float leverAside = 0;       // to the middle of the car. 0: as far as that is from the driver
    float knob = 0.023f;        // half of how thick it is, m
    float throws = 0.02f;       // how far it goes from the middle, ahead and back, m
    float fetch = 0.20f;        // how long the hand takes to get there, to move it, s
    float push = 0.12f;
    float stay = 0.14f;         // how long it stays on it after that: the next shift may come at once
    float leave = 0.32f;        // and how long it takes to get back to the rim
    // How a hand holds it
    float radius = 0;           // from the wheel's middle to the middle of its rim, m. 0: as the game's own hands show
    float tube = 0.013f;        // half of how thick the rim is, m
    float grasp = 1;            // how far the fingers close round it: 1 all the way
    float round = 0;            // the hand turned round the rim by this much more, its back towards him
    float forward = 0, off = 0;  // the rim lies further towards its fingers, and the palm further off it, by this much, m
    float slant = 27 * kDeg;    // the hand lies across the rim by this much at the most, to be in line with the arm
    float elbowRest = 18 * kDeg;  // the elbows are this far out from hanging down,
    float elbow = 58 * kDeg;    // and come up by this much as the hand goes over to the other side
    float up = 0, right = 0, out = 0, closer = 0;  // the wheel's middle moved up and to the right, the rim wider, and nearer to him, m
    // The same for a body that is drawn at SIZE: a skeleton's metres are that much longer
    Tune of(float size) const {
        Tune t = *this;
        for (float* m : {&t.lift, &t.radius, &t.tube, &t.up, &t.right, &t.out, &t.closer, &t.forward, &t.off, &t.leverAhead,
                         &t.leverDown, &t.leverAside, &t.knob, &t.throws})
            *m /= size;
        return t;
    }
};

// ---- the wheel ------------------------------------------------------------------------------------------------------

struct Motion {  // the car's own, in its axes
    float ahead = 0, aside = 0;  // m/s, to the front and to the right
    float speed() const { return std::hypot(ahead, aside); }
    // How much of a slide it is, 0 .. 1: the tail out by 7 degrees .. by 18
    float sliding() const {
        if (!(ahead >= 4)) return 0;
        return smooth((std::fabs(std::atan2(aside, ahead)) - 7 * kDeg) / (11 * kDeg));
    }
};

struct Rim {
    float most = 135 * kDeg;  // the furthest the game turns this car's own wheel
    float at = 0, speed = 0;
    float left = 0;           // how far it has still to go
    float room = 1;           // how much of the lock there is a use for
    float clock = 0;
    float slid = 0;           // 0 .. 1: the car slides, or did a moment ago (from one side to the other it goes straight)
    float held = 0;           // where he has it, in a slide
    float fast = 300 * kDeg, push = 300 * kDeg, eager = 7.5f;  // the quickest it is turned now, how hard, and how soon it is there
    bool fresh = true;

    void reset() { *this = Rim(); }
    // The wheel angle that has the tyres at their limit at this speed: the bend they can hold and the slip they need for it
    static float useful(float v) { return (2.7f * 9.5f / std::max(v * v, 1.f) + 0.07f) * 15; }

    // GAME: the angle the game would give the wheel now. Returns what it gets instead. ON false: back to the game's own
    // at the same pace (rests() once it is there).
    float step(float game, float dt, const Tune& t, Motion car = {}, bool on = true) {
        if (!std::isfinite(game)) return at;
        if (!std::isfinite(car.speed())) car = {};
        // (135 in cars; a model that says nothing of it has 360)
        if (std::fabs(game) > most * 1.04f) most = std::max(360 * kDeg, std::fabs(game));
        dt = std::clamp(dt, 0.f, 0.1f);
        const float v = car.speed(), now_ = car.sliding();
        slid += (now_ - slid) * (1 - std::exp(-dt / (now_ > slid ? 0.08f : 0.7f)));
        const float slide = slid;
        const float fit = 1 - t.grip * (1 - slide) * (1 - std::min(1.f, useful(v) / t.lock));
        if (fresh) fresh = false, at = game, speed = 0, room = fit;  // (it sets off from where the game has it)
        room += (fit - room) * (1 - std::exp(-dt / 0.25f));
        const float share = std::clamp(game / most, -1.f, 1.f);
        float want = on ? share * t.lock * room : game;
        if (dt <= 0) return at;
        clock += dt;
        if (on && v > 8) {
            const float n = std::sin(clock * 1.9f) + 0.7f * std::sin(clock * 3.1f + 1) + 0.4f * std::sin(clock * 5.3f + 2);
            want += t.life * 0.5f * n * std::min(1.f, (v - 8) / 15) * (1 - slide);
        }
        held = std::clamp(held, want - t.steady * slide, want + t.steady * slide);
        if (on) want = held;
        const float way = want - at;
        // Back to the middle: what it still has to go is no more than where it is, on the same side
        const bool home = at * way < 0 && std::fabs(way) < std::fabs(at) * 1.1f;
        fast = t.calm + (t.brisk - t.calm) * smooth((std::fabs(way) - 90 * kDeg) / (220 * kDeg));
        fast *= 1 - 0.3f * smooth((v - 14) / 20);  // (gently on a fast road)
        if (home) fast = std::max(fast, t.back * smooth(v / 6));
        fast += (t.slide - fast) * slide;
        if (!on) fast = t.slide;
        // A movement that gathers way and dies away: never past where it is going
        eager = t.quickness * (1 + 0.6f * slide), push = std::max(fast, t.calm);
        for (float more = dt; more > 1e-6f;) {
            const float h = std::min(more, 0.004f);
            go(at, speed, want, h, fast, push, eager), more -= h;
        }
        left = want - at;
        return at;
    }
    bool rests(float game) const { return fresh || std::fabs(at - game) < 0.02f; }
    // One short step of it
    static void go(float& at, float& speed, float want, float h, float fast, float push, float w) {
        const float next = std::clamp(speed + (w * w * (want - at) - 2 * w * speed) * h, -fast, fast);
        // (arms have to get it going: that takes a tenth of a second or so. To slow it down they are three times as quick)
        const float gain = push / 0.18f * h, lose = gain * 3;
        speed = std::clamp(next, speed - (speed > 0 ? lose : gain), speed + (speed < 0 ? lose : gain));
        at += speed * h;
    }
};

// Where the rim is bound, for the hands: LEFT of it to go, at SPEED now
struct Bound {
    float left = 0, speed = 0, fast = 440 * kDeg, push = 440 * kDeg, eager = 7.5f;
    Bound() = default;
    explicit Bound(const Rim& r) : left(r.left), speed(r.speed), fast(r.fast), push(r.push), eager(r.eager) {}
    float after(float time) const {  // how far it will have gone by then
        float at = 0, v = speed;
        for (float more = std::min(time, 1.f); more > 1e-6f; more -= 0.01f) Rim::go(at, v, left, std::min(more, 0.01f), fast, push, eager);
        return at;
    }
};

// ---- the hands ------------------------------------------------------------------------------------------------------

// The gear lever: a shift takes it from one gear's place in the gate to the other's, through the middle
struct Lever {
    int gear = 0, next = 0, then = 0;  // where it is, where it goes, and where to after that
    float gone = 1;                    // 0 .. 1 of the way
    // A gear's place, x to his right and y ahead: 1 3 5 in front, 2 4 6 behind, reverse behind beyond them
    static Vec gate(int gear) {
        if (gear == 0) return {};
        if (gear < 0) return {2, -1, 0};
        return {float(std::min((gear - 1) / 2, 3) - 1), gear % 2 ? 1.f : -1.f, 0};
    }
    Vec at() const {
        const Vec a = gate(gear), b = gate(next);
        const float u = smooth(gone);
        if (std::fabs(a.x - b.x) < 0.1f) return mix(a, b, u);
        // (out of the one, across, into the other)
        return {a.x + (b.x - a.x) * smooth((u - 0.2f) / 0.6f), a.y * (1 - smooth(u / 0.45f)) + b.y * smooth((u - 0.55f) / 0.45f), 0};
    }
};

// Hand 0 is the left one, 1 the right one. INWARD is how far a hand is from the wheel's side, its 9 or 3 o'clock, towards
// the top and over: 90 degrees at the top, 180 at the other side.
struct Hand {
    enum Leg : uint8_t { RIM, THERE, LEVER, BACK };  // at the wheel; on its way to the gear lever, on it, on its way back
    Leg leg = RIM;
    float home = 0;         // where it rests, round from the top
    float at = 0;           // where it is
    bool moves = false;     // off the rim, on its way from one place on it to another. Both go round with the rim
    float from = 0, to = 0, gone = 0, takes = 1;
    float aims = 0;         // where the place it is bound for will be by then, or a little before it: it comes to the rim going along with it
    float wide = 1;         // 0 a step along the rim .. 1 right across
    float rise = 1;         // how high it goes on the way: over the other arm, or under it
    bool above = true;      // and along the rim, as the arm that reaches over does, or straight across
    bool over = false;      // it takes the rim on the far side of the other hand
    float shut = 1;         // 0 the hand is open .. 1 its fingers are round the rim
    float way() const { return moves ? std::clamp(gone / takes, 0.f, 1.f) : 0.f; }
    float lifted() const { return moves ? std::sin(kPi * way()) * (0.12f + 0.88f * wide) * rise : 0.f; }  // 0 on the rim .. 1 furthest off it
};

static constexpr float kApart = 42 * kDeg;  // a hand is 9 cm wide, and that is 14 cm of the rim
static constexpr float kCrossed = 175 * kDeg;  // (hands at one place are 180 from their two sides)
static constexpr float kFree = 180 * kDeg - kApart;  // (and two side by side this much)
static constexpr float kWorth = 35 * kDeg;
static constexpr float kTwo = 2 * kPi;

// He looks ahead. One hand goes up and over with the rim, U from its side, the other comes down, at D. Of all the ways to get
// the rim to the end of the turn he takes the one with the fewest changes and the least turning without a hand in sight on it.
// The one that goes up takes the rim again down at its own side, and the one that comes down at the top, beside the other: so
// their arms don't cross. Reaching over the other one costs extra, and is worth it only with a long way to go
struct Ahead {
    const Tune& t;
    float first, next;  // how far the rim goes while a hand is off it: now, and later in the turn
    float home;
    struct Step {
        float cost = 0, wait = 0, place = 0;  // WAIT: the rim goes this much further before
        int who = 0;                          // 1 the one that goes up lets go, -1 the other
    };
    static constexpr int kDeep = 4;  // he sees this many changes ahead
    Step best(float u, float d, float left, int deep = kDeep) const {
        Step b;
        b.cost = 1e9f;
        if (left <= t.across - u && left <= d + t.low) {
            // Both hold on to the end of it. (Hands that are both low by then are out of his sight, and arms that are crossed
            // are to come apart)
            b.cost = 0.03f * (std::fabs(u + left - home) + std::fabs(d - left - home)) +
                     t.high * smooth((1.5f * home - u - d) / home) + (u + d > kFree + 0.1f ? t.cross + 2 * left : 0);
            if (b.cost <= t.change) return b;
        }
        if (deep == 0) {
            b.cost = std::min(b.cost, t.change * (1 + left / (80 * kDeg)));
            return b;
        }
        const float off = deep == kDeep ? first : next, seen = -t.under;
        // The moments for it: now; as late as the other one can do without it in sight; as late as it can itself; and when one of
        // them can't hold on any longer
        const float when[5] = {0, d - seen - off, t.over - u, d - seen, std::min(t.across - u, d + t.low) - 1e-3f};
        for (int i = 0; i < 5; i++) {
            const float w = when[i];
            if (w < 0 || w > left || (i > 0 && (w < 1e-3f || u + w > t.across || d - w < -t.low))) continue;
            const float goes = std::min(off, left - w), rest = left - w - goes, u0 = u + w, u1 = u0 + goes, d1 = d - w - goes;
            // (until then, with both on it)
            const float before = t.change + std::max(0.f, std::min(w, seen - u) - std::max(0.f, d - seen)) + (u + d > kFree + 0.1f ? 2 * w : 0);
            const auto look = [&](int who, float place, float c) {
                c += before;
                if (c >= b.cost) return;
                c += who > 0 ? best(place, d1, rest, deep - 1).cost : best(u1, place, rest, deep - 1).cost;
                if (c < b.cost) b.cost = c, b.wait = w, b.place = place, b.who = who;
            };
            const float pu = std::min(std::clamp(home - rest, -t.takeUnder, t.takeOver), kFree - d1);
            const float pd = std::min(std::clamp(home + rest, -t.takeUnder, t.takeOver), kFree - u1);
            // (in the meantime the other one goes out of his sight, or as far as it can reach)
            if (u1 - pu >= kWorth) look(1, pu, std::clamp(seen - d1, 0.f, goes) + 3 * std::max(0.f, -t.low - d1));
            const float c = std::clamp(seen - u0, 0.f, goes) + 3 * std::max(0.f, u1 - t.across) + 0.3f * std::max(0.f, u1 - t.over);
            if (pd - d1 >= kWorth) look(-1, pd, c);
            // (or beyond the other one, over its arm)
            const float beyond = 360 * kDeg - kFree - u1;
            if (beyond < t.beyond && beyond > pd && home + rest > beyond) look(-1, std::clamp(home + rest, beyond, std::max(beyond, t.takeOver + 10 * kDeg)), c + t.cross);
        }
        return b;
    }
};

struct Hands {
    Hand hand[2];
    Lever lever;
    float rim = 0, still = 0;
    int upper = 1;            // the one that reached over the other arm last
    float raise[2] = {0, 0};  // 0 .. 1.5: that arm reaches over to the other side, its elbow up
    float stays = 0;          // how long a hand has been on the lever with nothing to do
    bool fresh = true;
    uint32_t taken = 0, slipped = 0, shifts = 0;  // for the log: times one took the rim again; frames the rim slipped through one; shifts

    static float side(int k) { return k == 0 ? 1.f : -1.f; }
    static float base(int k) { return k == 0 ? -90 * kDeg : 90 * kDeg; }
    static float inward(int k, float at) { return (at - base(k)) * side(k); }
    static float outAt(int k, float in) { return base(k) + in * side(k); }
    // Where it is, or is on its way
    float where(int k) const {
        const Hand& h = hand[k];
        return h.moves ? h.from + (h.aims - h.from) * smooth(h.way()) : h.at;
    }

    void rest(float left, float right) {
        for (int k = 0; k < 2; k++) {
            const float was = hand[k].home;
            hand[k].home = k ? right : left;
            if (hand[k].leg != Hand::RIM) continue;
            if (fresh) hand[k].at = hand[k].home, hand[k].moves = false;
            else if (!hand[k].moves && std::fabs(hand[k].at - was) < 0.02f) hand[k].at = hand[k].home;
        }
    }
    void reset() { *this = Hands(); }

    // He shifts: hand K goes to the lever, or moves it on if it is there
    void shift(int k, int gear, int next, const Tune& t) {
        Hand& h = hand[k];
        shifts++;
        lever.then = next;
        if (h.leg == Hand::THERE) return void(lever.next = next);
        if (h.leg == Hand::LEVER) return;
        lever.gear = gear, lever.next = next, lever.gone = 0, stays = 0;
        const float was = where(k);
        if (inward(k, was) + inward(1 - k, where(1 - k)) < kCrossed) upper = k;
        h.leg = Hand::THERE, h.moves = true, h.from = was, h.at = h.to = h.aims = outAt(k, kLever), h.gone = 0;
        h.takes = std::max(t.fetch, 0.02f), h.wide = h.rise = 1, h.above = false;
    }

    // ON: which hands hold the wheel (the other is at the window, on the phone). BOUND: where the rim is going
    void step(float now, float dt, const Tune& t, const bool on[2], const Bound& bound = {}) {
        dt = std::clamp(dt, 0.f, 0.1f);
        if (fresh) fresh = false, rim = now;
        float by = now - rim;
        rim = now;
        // (no hand turns it like that: the wheel has been put somewhere else, as when he gets in)
        if (std::fabs(by) > 1500 * kDeg * dt + 10 * kDeg) by = 0;
        const float speed = dt > 0 ? by / dt : 0, rate = std::fabs(speed);
        still = rate < 45 * kDeg ? still + dt : 0;
        const auto there = [&](int k) { return on[k] && (hand[k].leg == Hand::RIM || hand[k].leg == Hand::BACK); };
        const bool at[2] = {there(0), there(1)};  // (at the wheel, that is)
        // (one hand alone goes over further: there is none to hold the wheel while it lets go)
        const bool alone = at[0] != at[1];
        const float across = t.across + (alone ? 25 * kDeg : 0), low = t.low;
        for (int k = 0; k < 2; k++) {
            Hand& h = hand[k];
            if (!on[k]) {  // (it comes back to where it rests)
                h.leg = Hand::RIM, h.moves = false, h.at = h.home, h.shut = 1;
                continue;
            }
            if (h.leg == Hand::LEVER) {
                shiftOn(k, dt, t);
            } else if (h.leg == Hand::THERE) {
                h.from += by * std::max(0.f, 1 - h.way() / 0.45f), h.gone += dt;
                if (h.gone >= h.takes) h.leg = Hand::LEVER, h.moves = false, h.at = h.to;
            } else if (h.moves) {
                // (it goes along with the rim a little as it lets go, and again as it takes it)
                if (h.leg == Hand::RIM) h.from += by * std::max(0.f, 1 - h.way() / 0.45f);
                h.to += by, h.gone += dt;
                // (the rim goes on further than he thought, or not as far: he takes it at the place he is going for all the same)
                const float more = bound.after(h.takes - h.gone), is = inward(k, h.to + more);
                const float want = h.over && hand[1 - k].moves ? is : inward(k, place(k, more, bound.left - more, t, at[1 - k], h.over));
                h.to += (want - is) * side(k) * (1 - std::exp(-dt / 0.05f));
                aim(h, bound, dt);
                if (h.gone >= h.takes) h.leg = Hand::RIM, h.moves = false, h.at = h.to, taken++;
            } else {
                // (at the end of his reach the rim begins to slip through the hand, and doesn't stop it dead. Down there a
                // little before that: any lower and his forearm would be wrung)
                const float in = inward(k, h.at), past = by * side(k) > 0 ? in - across : 12 * kDeg - in - low;
                h.at += by * (1 - smooth(past / (20 * kDeg)));
                if (past > 0 && by != 0) slipped++;
            }
            // (on its way a hand is half open, as a hand is that does nothing; for a step along the rim it hardly opens)
            const float want = h.moves ? (h.way() < 0.72f ? 0.85f - 0.5f * h.wide : 0.85f) : 1;
            h.shut += (want - h.shut) * (1 - std::exp(-dt / 0.05f));
        }
        // He turns it hand over hand, and one hand at a time lets go. The quicker it goes the sooner he sees it coming
        const float pace = std::max(rate, std::fabs(bound.after(0.3f)) / 0.3f);
        const float takes = std::clamp(t.step / std::max(pace, 1e-3f), t.quick, t.move);
        const float way = speed < 0 ? -1.f : 1.f;
        const float then = bound.after(takes), soon = bound.after(0.05f) * way;
        const float togo = bound.left * way;
        int go = -1;
        float to = 0;
        const auto relieved = [&](int k) { return hand[1 - k].moves && hand[1 - k].over && hand[1 - k].way() > 0.72f && !hand[k].moves; };
        if (at[0] && at[1] && (relieved(0) || relieved(1))) {
            // The other one has reached over its arm and comes down on the rim: it lets go at once, back to its own side
            go = relieved(0) ? 0 : 1, to = place(go, then, bound.left - then, t, true);
        } else if (at[0] && at[1] && !hand[0].moves && !hand[1].moves) {
            const int u = way > 0 ? 0 : 1, d = 1 - u;
            const float in[2] = {inward(0, hand[0].at), inward(1, hand[1].at)};
            if (in[0] + in[1] > kFree + 2 * kDeg) {
                // (one that comes back to the wheel can find the other right across it: that one goes home first)
                go = rate < 45 * kDeg ? (in[0] > in[1] ? 0 : 1) : u, to = place(go, then, bound.left - then, t, true);
            } else if (rate >= 10 * kDeg) {
                const Ahead look{t, then * way, pace * takes, inward(0, hand[0].home)};
                const Ahead::Step s = look.best(in[u], in[d], togo);
                if (s.who != 0 && s.wait <= soon) go = s.who > 0 ? u : d, to = outAt(go, s.place);
            }
        } else if (alone && rate >= 10 * kDeg) {
            // (one hand alone lets go at the end of its reach)
            const int k = at[0] ? 0 : 1;
            const float in = inward(k, hand[k].at), room = way * side(k) > 0 ? across - in : in + low;
            if (!hand[k].moves && togo > room && soon > room) {
                to = place(k, then, bound.left - then, t, false);
                if (std::fabs(to - hand[k].at - then) >= kWorth) go = k;
            }
        }
        if (go >= 0) {
            send(go, to, takes, then, at[0] && at[1]);
        } else if (still > t.settle) {
            // Back to their places. The one that is further over first, or it would be in the other's way
            const bool straight = std::fabs(now) < 15 * kDeg;
            const auto away = [&](int k) { return at[k] ? std::fabs(hand[k].at - hand[k].home) : 0.f; };
            const auto due = [&](int k) { return away(k) >= (straight ? 14 : 72) * kDeg && (straight || away(k) > 150 * kDeg || still > 2 * t.settle); };
            int k = away(1) > away(0) ? 1 : 0;
            if (at[0] && at[1] && inward(k, hand[k].home) > free(1 - k, 0)) k = 1 - k;
            if (due(k) && !hand[k].moves && !(at[1 - k] && hand[1 - k].moves)) {
                to = place(k, 0, 0, t, at[1 - k]);
                if (std::fabs(to - hand[k].at) >= 10 * kDeg) send(k, to, t.move * 1.15f, 0);
            }
        }
        // The lever is where it is to be: back to the wheel, to where the rest of the turn will have that hand at its place
        for (int k = 0; k < 2; k++) {
            Hand& h = hand[k];
            if (h.leg != Hand::LEVER || stays < t.stay || (at[1 - k] && hand[1 - k].moves && stays < t.stay + 0.25f)) continue;
            const float after = bound.after(t.leave);
            const float back = place(k, after, bound.left - after, t, at[1 - k]);
            h.at = outAt(k, kLever);
            send(k, back, t.leave, after);
            h.leg = Hand::BACK, h.from = h.at, h.wide = h.rise = 1, h.above = false;
        }
        // Two hands aren't in one place: the one that is further over gives way
        if (at[0] && at[1] && !hand[0].moves && !hand[1].moves) {
            const float d = std::remainder(hand[1].at - hand[0].at, 2 * kPi), gap = kApart - std::fabs(d);
            if (gap > 0) {
                const float go_ = std::min(gap, 400 * kDeg * dt + 1e-4f) * (d < 0 ? -1.f : 1.f);
                const int k = inward(0, hand[0].at) > inward(1, hand[1].at) ? 0 : 1;
                hand[k].at += k ? go_ : -go_;
            }
        }
        // The further over its hand is the higher an elbow comes: that is how the forearm need not be wrung. Arms crossed,
        // the one that came last is above
        const float in[2] = {inward(0, where(0)), inward(1, where(1))};
        const float crossed = on[0] && on[1] ? smooth((in[0] + in[1] - 190 * kDeg) / (70 * kDeg)) : 0;
        for (int k = 0; k < 2; k++) {
            const float want = (smooth((in[k] - 60 * kDeg) / (115 * kDeg)) + 0.5f * smooth((in[k] - 165 * kDeg) / (70 * kDeg))) *
                                   (k == upper ? 1 : 1 - 0.45f * crossed) + (k == upper ? 0.25f * crossed : 0);
            raise[k] += (want - raise[k]) * (1 - std::exp(-dt / 0.06f));
        }
    }

private:
    static constexpr float kLever = -50 * kDeg;    // as far as the elbows go a hand on the lever is down there

    // It comes to where the rim will be, and for the last part it goes along with it
    static void aim(Hand& h, const Bound& bound, float dt) {
        const float more = std::max(h.takes - h.gone, 0.f), goes = bound.after(more), last = 0.4f * h.takes, r = std::min(more, last);
        const float want = h.to + goes - (more > 1e-3f ? goes / more : 0.f) * (r - r * r / (2 * last));
        h.aims += (want - h.aims) * (1 - std::exp(-dt / (0.001f + 0.05f * more / h.takes)));
    }
    // How far up and over the other hand can take the rim beside hand O and not cross its arm, once the rim has gone on by BY
    float free(int o, float by) const { return kFree - inward(o, (hand[o].moves ? hand[o].to : hand[o].at) + by); }
    // Where round the wheel hand K takes the rim, which goes on by BY until then and by REST after it: where the end of the turn
    // will have the hand back at its place, as far as it can reach and the other one isn't in its way
    float place(int k, float by, float rest, const Tune& t, bool other, bool over = false) const {
        const float in = std::clamp(inward(k, hand[k].home - rest), -t.takeUnder, t.takeOver);
        if (other && over) {
            const float beyond = free(1 - k, by) + 2 * kApart;
            return outAt(k, std::clamp(inward(k, hand[k].home - rest), beyond, std::max(beyond, t.takeOver + 10 * kDeg)));
        }
        return outAt(k, other ? std::min(in, free(1 - k, by)) : in);
    }
    // To: where round the wheel it is to take the rim, which goes on by BY until then
    void send(int k, float to, float takes, float by, bool at_ = false) {
        Hand& h = hand[k];
        h.moves = true, h.from = h.at, h.to = to - by, h.aims = to, h.gone = 0;
        h.takes = std::max({takes, std::fabs(to - h.at) / (560 * kDeg), 0.02f});
        h.wide = smooth((std::fabs(to - h.at) - 20 * kDeg) / (160 * kDeg));
        // (the one that lets go passes above the other. Arms that are crossed come apart again as they came together)
        if (inward(k, h.at) + inward(1 - k, where(1 - k)) < kCrossed) upper = k;
        h.above = upper == k, h.rise = h.above ? 1 : 0.6f;
        h.over = at_ && inward(k, to) + inward(1 - k, hand[1 - k].at + by) > 180 * kDeg;
        if (h.over) h.wide = 1;
    }
    // Hand K has the lever: it goes to where it is to be, and if he has shifted again meanwhile to the next
    void shiftOn(int k, float dt, const Tune& t) {
        if (lever.gone < 1) {
            const bool straight = std::fabs(Lever::gate(lever.gear).x - Lever::gate(lever.next).x) < 0.1f;
            lever.gone += dt / std::max(t.push * (straight ? 1 : 1.35f), 0.02f), stays = 0;
        } else if (lever.then != lever.next) {
            lever.gear = lever.next, lever.next = lever.then, lever.gone = 0;
        } else {
            lever.gear = lever.next, stays += dt;
        }
        hand[k].at = outAt(k, kLever);
    }
};

// ---- where the wheel is ---------------------------------------------------------------------------------------------

struct Wheel {
    Vec middle, axis;  // the axis to the driver, of length 1
    Vec up() const { return unit(Vec{0, 0, 1} - axis * axis.z); }
    Vec right() const { return cross(up(), axis); }
    float round(Vec p) const {  // clockwise from the top
        const Vec v = p - middle;
        return std::atan2(dot(v, right()), dot(v, up()));
    }
    float out(Vec p) const {
        const Vec v = p - middle;
        return length(v - axis * dot(v, axis));
    }
    float before(Vec p) const { return dot(p - middle, axis); }  // towards the driver
    Quat spun(float clockwise) const { return about(axis, -clockwise); }
    // Is that the wheel in front of his own seat?
    bool sane() const {
        return finite(middle) && finite(axis) && std::fabs(middle.x) < 0.3f && middle.y > 0.1f && middle.y < 1.1f &&
               std::fabs(middle.z) < 0.9f && axis.y < -0.15f && std::fabs(axis.x) < 0.35f &&
               std::fabs(length(axis) - 1) < 0.02f;
    }
    // A wrist there can be a hand's that holds the rim
    bool holds(Vec wrist, float loose = 0) const {  // (LOOSE: and so much beside it, m: one that held it just now)
        const float o = out(wrist), b = before(wrist);
        return o > 0.10f - loose && o < 0.30f + loose && b > -0.06f - loose && b < 0.16f + loose;
    }
};

// How a hand holds the rim: the rim's own circle
struct Ring {
    Wheel w;
    float radius = 0.185f;  // from the wheel's middle to the middle of the rim
    float before = 0;       // and how far that is from the wheel's bone towards the driver
    Vec knob{0.39f, 0.25f, 0.23f};  // and the gear lever's knob
    Vec out(float at) const { return w.up() * std::cos(at) + w.right() * std::sin(at); }
    Vec along(float at) const { return w.right() * std::cos(at) - w.up() * std::sin(at); }  // clockwise
    Vec point(float at) const { return w.middle + w.axis * before + out(at) * radius; }
};

// How wide a car's rim is: the game's own drivers hold it well, so it is told by where the joints of their fingers go round
// it. (650 looks at both hands in one car, recorded in the game: the mean of a hand's last two joints is 12 mm nearer to the
// wheel's middle than the rim, and 18 mm beyond it. How wide that rim is was measured in a picture of it, 187 mm.)
struct Gauge {
    static constexpr float kUsual = 0.187f;  // m
    float radius = kUsual, before = 0, time = 0;
    // OUT, BEFORE: that mean, from the wheel's middle. All in metres of the world
    bool see(float out, float front, float dt) {
        if (!(out > 0.13f && out < 0.29f && front > -0.045f && front < 0.02f)) return false;
        time = std::min(time + dt, 60.f);  // (a hand's own grip wanders by a centimetre, the rim doesn't)
        const float k = dt / (time + 1);
        radius += (out + 0.012f - radius) * k, before += (front + 0.018f - before) * k;
        return true;
    }
    Ring ring(const Wheel& w, const Tune& t, float size) const {
        Ring r;
        r.w = w, r.radius = (t.radius > 0 ? t.radius : std::clamp(radius, 0.155f, 0.275f)) / size + t.out / size;
        r.before = (t.radius > 0 ? 0.f : std::clamp(before, -0.02f, 0.03f)) / size + t.closer / size;
        return r;
    }
};

// The turn that takes one pair of ways at right angles to another
inline Quat frames(Vec a, Vec b, Vec toA, Vec toB) {
    const Quat q = arc(a, toA);
    const Vec is = turn(q, b);
    return unit(about(toA, std::atan2(dot(cross(is, toB), toA), dot(is, toB))) * q);
}
// Held between LOW and HIGH, softly
inline float within(float x, float low, float high) {
    const float mid = (low + high) * 0.5f, half = (high - low) * 0.5f;
    if (!(half > 1e-4f)) return mid;
    const float u = (x - mid) / half, u2 = u * u;
    return mid + half * u / std::sqrt(std::sqrt(1 + u2 * u2));
}
inline Vec beside(Vec v, Vec way) { return v - way * dot(v, way); }  // V without what goes along WAY

// ---- the arms -------------------------------------------------------------------------------------------------------

// A skeleton as the game has it once it is posed: N bones' places from their parents, one more entry, then the N bones'
// places in the skeleton. 48 bytes each: the turn (x, y, z, w), the place, the size (16 bytes each).
struct Bones {
    uint8_t* at = nullptr;
    int n = 0;
    static constexpr size_t kSize = 48;
    uint8_t* local(int b) const { return at + size_t(b) * kSize; }
    uint8_t* object(int b) const { return at + size_t(n + 1 + b) * kSize; }
    static Place read(const uint8_t* p) {
        float f[7];
        memcpy(f, p, sizeof(f));
        return {{f[0], f[1], f[2], f[3]}, {f[4], f[5], f[6]}};
    }
    // (the last of an entry's three rows is the bone's size)
    static void shrink(uint8_t* p, float to) {
        const float f[3] = {to, to, to};
        memcpy(p + 32, f, sizeof(f));
    }
    static void write(uint8_t* p, Place v) {
        const float f[7] = {v.q.x, v.q.y, v.q.z, v.q.w, v.t.x, v.t.y, v.t.z};
        memcpy(p, f, sizeof(f));
    }
};

constexpr int kArmBones = 480;
enum Part : uint8_t { BESIDE, UPPER, FORE, HAND };

// One arm: every bone that hangs from his collarbone. Where they are is worked out afresh in each picture: the hand is put
// round the rim as a hand holds it, in line with the forearm, the fingers bent until they lie on the rim. Of the game's own
// pose only the shoulder is taken, and how the muscles' small bones lie on the arm.
struct Arm {
    bool ok = false;     // its bones are known
    bool based = false;  // and how the game has them
    bool handy = false;  // and which of them are its fingers
    int k = 0;           // 0: the left one
    int collar = -1, above = -1, upper = -1, fore = -1, hand = -1, n = 0;
    int iu = -1, jf = -1, ih = -1;  // those three in the list
    uint16_t bone[kArmBones];   // parents first
    int16_t parent[kArmBones];
    int16_t up[kArmBones];      // the parent in this list, -1: the collarbone
    uint8_t part[kArmBones];
    Place base[kArmBones];      // each from its parent, as the game had it with the wheel (nearly) straight

    // The hand, in its own bone's axes, in the pose it was studied in
    Place open[kArmBones];      // its bones
    int8_t goes[kArmBones];     // and the finger bone each goes with: finger * 3 + which of its three, -1 none
    Vec along, thumb, palm;     // to the knuckles, to the thumb's side, out of the palm
    float knuckles = 0.09f, mid = 0, big = 1;  // how far the knuckles are from the wrist, their middle to the thumb's side, its size
    struct Finger {  // (0 is the thumb, then from the one beside it)
        Vec at[3], way[3];  // its joints, and where each bone points
        float len[3] = {0, 0, 0}, fan = 0;
    } finger[5];
    Vec hinge;              // what the elbow turns about, in the upper arm's axes
    bool hinged = false;
    float twisted = 0;      // the forearm's last twist, and how far the hand was short of the rim
    float shorts = 0;

    // PARENT(b): bone b's parent or -1, for every bone of the skeleton. False when it isn't an arm.
    template <class F>
    bool find(int side, int bones, int u, int f, int h, F&& parentOf) {
        *this = Arm();
        k = side;
        if (u < 0 || f < 0 || h < 0 || u >= bones || f >= bones || h >= bones) return false;
        const int c = parentOf(u);
        if (c < 0 || c >= bones) return false;
        const auto under = [&](int b, int top) {
            for (int i = 0; i < 64 && b >= 0 && b < bones; i++) {
                if (b == top) return true;
                b = parentOf(b);
            }
            return false;
        };
        if (!under(f, u) || !under(h, f)) return false;
        // (parents first. They have the lower numbers in every skeleton seen, so that one round does it)
        static uint8_t in[8192];
        if (bones > int(sizeof(in))) return false;
        memset(in, 0, size_t(bones));
        for (bool more = true; more;) {
            more = false;
            for (int b = 0; b < bones; b++) {
                if (b == c || in[b]) continue;
                const int p = parentOf(b);
                if (p < 0 || p >= bones || (p != c && !in[p])) continue;
                if (n == kArmBones) return n = 0, false;
                in[b] = 1, more = true;
                bone[n] = uint16_t(b), parent[n] = int16_t(p), up[n] = -1, goes[n] = -1;
                for (int i = n - 1; i >= 0 && p != c; i--) if (bone[i] == p) { up[n] = int16_t(i); break; }
                part[n] = up[n] < 0 ? uint8_t(BESIDE) : part[up[n]];
                if (b == u) part[n] = UPPER;
                if (b == f) part[n] = FORE;
                if (b == h) part[n] = HAND;
                if (b == u) iu = n;
                if (b == f) jf = n;
                if (b == h) ih = n;
                n++;
            }
        }
        if (iu < 0 || jf < 0 || ih < 0) return n = 0, false;
        collar = c, above = parentOf(c), upper = u, fore = f, hand = h;
        return ok = true;
    }

    // Which of the hand's bones are its fingers, and which way it points. HOLDS(i): bone i of the list from its parent, in any
    // pose of a hand: open, as the skeleton rests, or round the wheel, as the game has it. False: no telling.
    template <class F>
    bool study(F&& holds_) {
        handy = false;
        if (!ok) return false;
        static float reach[kArmBones], step[kArmBones];
        static int16_t next[kArmBones];
        for (int i = 0; i < n; i++) {
            reach[i] = step[i] = 0, next[i] = -1, goes[i] = -1;
            if (part[i] != HAND) continue;
            const Place r = i == ih ? Place{} : holds_(i);
            open[i] = i == ih ? r : open[up[i]] * r, step[i] = length(r.t);
            if (!finite(open[i].t)) return false;
        }
        for (int i = n - 1; i >= 0; i--)
            if (part[i] == HAND && i != ih && step[i] + reach[i] > reach[up[i]]) reach[up[i]] = step[i] + reach[i], next[up[i]] = int16_t(i);
        // The five longest rows of bones from the wrist
        struct Row { int at[8], n = 0; float len = 0; } row[5];
        int rows = 0;
        for (int i = 0; i < n; i++) {
            if (part[i] != HAND || i == ih || up[i] != ih) continue;
            Row r;
            for (int j = i; j >= 0 && r.n < 8; j = next[j]) {
                if (j != i && step[j] + reach[j] < 0.011f) break;  // (a small bone on the last one)
                if (j == i || step[j] > 0.006f) r.at[r.n++] = j;
                if (j != i) r.len += step[j];
            }
            if (r.n < 3 || r.len < 0.035f) continue;
            if (rows < 5) { row[rows++] = r; continue; }
            int least = 0;
            for (int j = 1; j < 5; j++) if (row[j].len < row[least].len) least = j;
            if (r.len > row[least].len) row[least] = r;
        }
        if (rows < 5) return false;
        // The thumb: the one row that has fewer bones than the others, or else the one that points away from them
        int t = -1, fewest = 99, count = 0;
        for (int i = 0; i < 5; i++) {
            if (row[i].n < fewest) fewest = row[i].n, t = i, count = 1;
            else if (row[i].n == fewest) count++;
        }
        const auto end = [&](int i) { return unit(open[row[i].at[row[i].n - 1]].t); };
        if (count != 1) {
            float worst = 2;
            for (int i = 0; i < 5; i++) {
                Vec others;
                for (int j = 0; j < 5; j++) if (j != i) others = others + end(j);
                const float d = dot(end(i), unit(others));
                if (d < worst) worst = d, t = i;
            }
        }
        // The others' knuckles: the first bone well away from the wrist. In order from the thumb
        int first[5] = {0, 0, 0, 0, 0}, order[5] = {t, 0, 0, 0, 0}, got = 1;
        for (int i = 0; i < 5; i++) {
            if (i == t) continue;
            while (first[i] < row[i].n && length(open[row[i].at[first[i]]].t) < 0.055f) first[i]++;
            if (first[i] + 2 >= row[i].n) return false;
            order[got++] = i;
        }
        const Vec by = open[row[t].at[1]].t;
        const auto knuckle = [&](int i) { return open[row[i].at[first[i]]].t; };
        std::sort(order + 1, order + 5, [&](int a, int b) { return length(knuckle(a) - by) < length(knuckle(b) - by); });
        Vec sum;
        for (int f = 1; f < 5; f++) sum = sum + knuckle(order[f]);
        sum = sum * 0.25f;
        along = unit(sum), thumb = unit(beside(knuckle(order[1]) - knuckle(order[4]), along));
        palm = k == 0 ? cross(along, thumb) : cross(thumb, along);
        knuckles = dot(sum, along), mid = dot(sum, thumb), big = std::clamp(knuckles / 0.09f, 0.7f, 1.3f);
        if (!(knuckles > 0.05f && knuckles < 0.14f)) return false;
        for (int f = 0; f < 5; f++) {
            const Row& r = row[order[f]];
            const int from = first[order[f]];
            Finger& g = finger[f];
            for (int j = 0; j < 3; j++) g.at[j] = open[r.at[from + j]].t, goes[r.at[from + j]] = int8_t(f * 3 + j);
            for (int j = 0; j < 2; j++) g.len[j] = length(g.at[j + 1] - g.at[j]), g.way[j] = unit(g.at[j + 1] - g.at[j]);
            if (from + 3 < r.n) g.len[2] = length(open[r.at[from + 3]].t - g.at[2]), g.way[2] = unit(open[r.at[from + 3]].t - g.at[2]);
            else {  // (the last one has none to point to: it lies on its own as the one before it does)
                const Quat a = open[r.at[from + 1]].q, b = open[r.at[from + 2]].q;
                g.len[2] = g.len[1] * 0.8f, g.way[2] = unit(turn(b * conj(a), g.way[1]));
                if (dot(g.way[2], g.way[1]) < 0.3f) g.way[2] = g.way[1];
            }
            g.fan = std::atan2(dot(g.way[0], thumb), dot(g.way[0], along));
            if (!(g.len[0] > 0.01f && g.len[1] > 0.008f)) return false;
        }
        for (int i = 0; i < n; i++)
            if (part[i] == HAND && i != ih && up[i] != ih && goes[i] < 0) goes[i] = goes[up[i]];
        return handy = true;
    }

    static constexpr float kRoll = 11 * kDeg;  // the thumb's side of the palm is further off the rim than the little finger's
    // The fingers, SHUT round a rim that goes SLANT across the hand: how each of their bones is turned, and where from, to
    struct Fist {
        Quat q[15];
        Vec from[15], to[15];
    };
    // Where the rim goes through the hand: across the knuckles, pressed into the palm, as with the game's own drivers
    float ahead(const Tune& t) const { return knuckles - 0.012f * big + t.forward; }
    float deep(const Tune& t) const { return t.tube + 0.0115f * big + t.off; }
    Vec through(const Tune& t) const { return along * ahead(t) + thumb * mid + palm * deep(t); }
    // (the gear lever's knob is thicker, and lies in the palm)
    Tune forKnob(const Tune& t) const {
        Tune k = t;
        k.tube = t.knob, k.forward = -0.016f * big, k.off = 0;
        return k;
    }
    void fist(const Tune& t, float shut, float slant, Fist& out) const {
        const float gap[3] = {t.tube + 0.0085f * big, t.tube + 0.0075f * big, t.tube + 0.0055f * big};
        static const float kMost[3] = {86 * kDeg, 112 * kDeg, 70 * kDeg}, kLoose[3] = {16 * kDeg, 30 * kDeg, 18 * kDeg};
        for (int f = 1; f < 5; f++) {
            const Finger& g = finger[f];
            // (fingers turn a little at the knuckles to come round the rim squarely, and in a fist they come together)
            static const float kClose[5] = {0, -6 * kDeg, 1 * kDeg, 2 * kDeg, 5 * kDeg};
            const float fan = g.fan * (0.65f - 0.5f * shut) + (kClose[f] - std::clamp(slant * 0.45f, -18 * kDeg, 18 * kDeg)) * shut;
            // The rim where this finger crosses it: so far ahead of its knuckle, and so far out from the palm's bones (further
            // at the thumb's side: the heel of a hand lies closer)
            const float kl = ahead(t) - dot(g.at[0], along), ks = mid - dot(g.at[0], thumb);
            const float where = (kl * std::cos(slant) - ks * std::sin(slant)) / std::max(0.5f, std::cos(fan + slant)), high = deep(t) - ks * std::tan(kRoll) - dot(g.at[0], palm);
            float x = 0, z = 0, sum = 0, loose = 0;
            const Vec on = along * std::cos(fan) + thumb * std::sin(fan), about_ = cross(on, palm);
            const Vec was = cross(along * std::cos(g.fan) + thumb * std::sin(g.fan), palm);
            Vec p = g.at[0];
            for (int j = 0; j < 3; j++) {
                // Bent until it lies on the rim
                const float dx = where - x, dz = high - z, d = std::max(std::hypot(dx, dz), 1e-4f);
                const float to = std::atan2(dz, dx) - std::asin(std::min(1.f, gap[j] / d));
                const float bend = std::clamp(std::remainder(to - sum, 2 * kPi), j ? 0.f : -5 * kDeg, kMost[j]) * t.grasp;
                sum += bend, loose += kLoose[j];
                x += g.len[j] * std::cos(sum), z += g.len[j] * std::sin(sum);
                const float a = loose + (sum - loose) * shut;
                const Vec way = on * std::cos(a) + palm * std::sin(a);
                const int i = f * 3 + j;
                out.q[i] = frames(g.way[j], unit(beside(was, g.way[j])), way, about_);
                out.from[i] = g.at[j], out.to[i] = p;
                p = p + way * g.len[j];
            }
        }
        // The thumb comes round from the other side, a little to the side as it goes, and its end lies on the rim
        const Finger& g = finger[0];
        const Vec rim = unit(along * std::sin(slant) + thumb * std::cos(slant) + palm * std::tan(kRoll)), middle = through(t);
        static const float kThumb[3][3] = {{0.74f, 0.42f, 0.52f}, {0.80f, 0.34f, 0.50f}, {0.93f, 0.16f, 0.33f}};
        static const float kFlesh[3] = {0.0135f, 0.0115f, 0.0095f};
        Quat had;
        Vec p = g.at[0];
        for (int j = 0; j < 3; j++) {
            Vec to = unit(along * kThumb[j][0] + thumb * kThumb[j][1] + palm * kThumb[j][2]);
            const float want = t.tube + kFlesh[j] * big;
            for (int i = 0; i < 4; i++) {  // (off the rim where it would be in it; and the last bone goes to it)
                const Vec off = beside(p + to * g.len[j] - middle, rim);
                const float d = length(off);
                if (d < want || j == 2) to = unit(to * g.len[j] + off * ((want - d) / std::max(d, 1e-4f)));
            }
            const Vec way = unit(mix(g.way[j], to, shut), g.way[j]);
            had = unit(arc(unit(turn(had, g.way[j])), way) * had);
            out.q[j] = had, out.from[j] = g.at[j], out.to[j] = p;
            p = p + way * g.len[j];
        }
    }

    // Where the elbow is, the wrist being there: hanging down and SWIVEL out from that
    static Vec elbowOf(int k, Vec sh, Vec wrist, float l1, float l2, float swivel, Vec* pole = nullptr) {
        const Vec to = wrist - sh, dir = unit(to, {0, 1, 0});
        const float reach = std::clamp(length(to), std::fabs(l1 - l2) + 0.01f, (l1 + l2) * 0.998f);
        const Vec down = unit(beside(Vec{0, 0, -1}, dir), {0, -1, 0});
        Vec side = cross(dir, down);
        if (dot(side, Vec{k ? 1.f : -1.f, 0, 0}) < 0) side = side * -1;
        const Vec way = down * std::cos(swivel) + side * std::sin(swivel);
        if (pole) *pole = way;
        const float cosA = std::clamp((l1 * l1 + reach * reach - l2 * l2) / (2 * l1 * reach), -1.f, 1.f);
        return sh + dir * (l1 * cosA) + way * (l1 * std::sqrt(1 - cosA * cosA));
    }

    // A forearm: which way it goes, where the thumb points with the palm turned to the other hand (away from the elbow), and
    // where it points with the palm down
    struct Lie {
        Vec fore, up, in;
        Lie(int k, Vec fore_, Vec hinge) : fore(fore_), up(unit(cross(hinge, fore_))), in(k ? cross(up, fore) : cross(fore, up)) {}
    };
    static Vec hingeOf(Vec pole, Vec dir) { return unit(cross(pole, dir), {1, 0, 0}); }
    // The hand in line with its forearm, twisted by TWIST: 0 the thumb up, more and the palm comes to lie down
    Quat straight(const Lie& f, float twist) const { return frames(along, thumb, f.fore, f.up * std::cos(twist) + f.in * std::sin(twist)); }
    // What of a hand's turn is the forearm's twist (an arm has about 80 degrees each way, and some of the wrist's). ABOUT_: it
    // is no more than half a turn from there
    float twistOf(Quat q, const Lie& f, float about_) const {
        const Vec l = turn(q, along), to = turn(arc(l, f.fore), turn(q, thumb));
        return about_ + std::remainder(std::atan2(dot(to, f.in), dot(to, f.up)) - about_, 2 * kPi);
    }

    // How the hand lies round the rim's own axis, the forearm coming at FROM: 0 straight on from the driver, 90 degrees from
    // the wheel's middle outwards. The palm lies on the outer side of the rim and the rim in the crook of the thumb, and the
    // wrist makes up for the rest, as with the game's own drivers.
    static float handBend(float from) { return 12 * kDeg + 34 * kDeg * smooth((from - 12 * kDeg) / (65 * kDeg)); }

    // The hand round the rim at AT, in line with its forearm as far as a hand can lie across a rim
    struct Hold {
        Place hand;
        float slant = 0;
        float twist = 0;  // the forearm's, and the wrist's bend after that
        Quat bend;
        float tube = 0, forward = 0, off = 0;  // what it is closed round, and how that lies in it (as in Tune)
        void round(const Tune& t) { tube = t.tube, forward = t.forward, off = t.off; }
    };
    Hold holds(const Ring& ring, float at, Vec sh, float l1, float l2, float swivel, const Tune& t) const {
        const Vec rim = ring.along(at) * (k ? -1.f : 1.f), outward = ring.out(at), axis = ring.w.axis, middle = ring.point(at);
        const Vec in = through(t);
        Hold h;
        Vec wrist = middle + axis * 0.05f - unit(middle - sh) * (0.08f * big);
        for (int i = 0; i < 5; i++) {
            const Vec arm = unit(wrist - elbowOf(k, sh, wrist, l1, l2, swivel));
            const float bend = handBend(std::atan2(dot(arm, outward), -dot(arm, axis))) + t.round;
            const float across = std::asin(std::clamp(dot(arm, rim), -1.f, 1.f));
            h.slant = within(across * 0.85f, -t.slant * 0.8f, t.slant);
            const Vec straight = outward * std::sin(bend) - axis * std::cos(bend);
            const Vec l = straight * std::cos(h.slant) + rim * std::sin(h.slant), s = rim * std::cos(h.slant) - straight * std::sin(h.slant);
            const Vec to = k ? cross(s, l) : cross(l, s);  // (out of the palm)
            h.hand.q = frames(along, thumb, l, s * std::cos(kRoll) - to * std::sin(kRoll));
            wrist = middle - turn(h.hand.q, in);
        }
        h.hand.t = wrist;
        // (the further over the more it is twisted, and a higher elbow takes that off again)
        wring(h, sh, l1, l2, swivel, 10 * kDeg + 0.9f * Hands::inward(k, at) - swivel);
        h.round(t);
        return h;
    }
    // What of H is the forearm's twist, about so much, and what the wrist's bend
    void wring(Hold& h, Vec sh, float l1, float l2, float swivel, float about_) const {
        Vec pole;
        const Lie f(k, unit(h.hand.t - elbowOf(k, sh, h.hand.t, l1, l2, swivel, &pole)), hingeOf(pole, unit(h.hand.t - sh, {0, 1, 0})));
        h.twist = twistOf(h.hand.q, f, about_), h.bend = conj(straight(f, h.twist)) * h.hand.q;
    }
    // The hand on the gear lever: its palm on the knob, the thumb's side a little higher, the wrist bent back as far as
    // makes it half as steep as the forearm
    Hold grabs(Vec knob, Vec sh, float l1, float l2, float swivel, const Tune& t) const {
        const Tune tk = forKnob(t);
        const Vec in = through(tk);
        Hold h;
        Vec wrist = knob + Vec{0, -0.08f, 0.05f} * big;
        for (int i = 0; i < 5; i++) {
            const Vec arm = unit(wrist - elbowOf(k, sh, wrist, l1, l2, swivel));
            const Vec l = unit(arm + unit(Vec{arm.x, arm.y, 0}, {0, 1, 0}));
            h.hand.q = frames(along, thumb, l, unit(beside(Vec{k ? -0.94f : 0.94f, 0, 0.34f}, l)));
            wrist = knob - turn(h.hand.q, in);
        }
        h.hand.t = wrist;
        wring(h, sh, l1, l2, swivel, 65 * kDeg);
        h.round(tk);
        return h;
    }
    // H, gone round with the wheel by so much
    Hold rolled(const Ring& ring, Hold h, float by, Vec sh, float l1, float l2, float swivel) const {
        const Quat q = ring.w.spun(by);
        h.hand = {q * h.hand.q, ring.w.middle + turn(q, h.hand.t - ring.w.middle)};
        wring(h, sh, l1, l2, swivel, h.twist);
        return h;
    }

    // The middle of its four fingers' last two joints
    Vec grip(const Bones& s) const {
        Vec sum;
        int joints = 0;
        for (int i = 0; i < n; i++)
            if (goes[i] > 2 && goes[i] % 3 && (up[i] < 0 || goes[up[i]] != goes[i])) sum = sum + Bones::read(s.object(bone[i])).t, joints++;
        return joints ? sum * (1.f / float(joints)) : Vec{NAN, NAN, NAN};
    }

    // How the game has the arm now: kept, AMOUNT of it (1: all at once)
    void learn(const Bones& s, float amount) {
        for (int i = 0; i < n; i++) {
            const Place l = inverse(Bones::read(s.object(parent[i]))) * Bones::read(s.object(bone[i]));
            base[i] = based && amount < 1 ? mix(base[i], l, amount) : l;
            if (!finite(base[i].t)) { based = false; return; }
        }
        based = true;
    }

    // What an arm is to do in this picture: where its shoulder, its hand and its elbow are to be
    struct Plan {
        Place collar;    // the collarbone, which comes along for a long reach
        Vec shoulder;
        float l1 = 0, l2 = 0, swivel = 0;
        Hold to;
        float off = 0;   // 0 the hand holds the rim .. 1 it is well on its way, and can go round something
        float shut = 1, share = 0;
        float at = 0;         // where round the wheel that is
        bool leaves = false;  // on its way to the gear lever
        bool ok = false;
    };
    Hold had;  // how it was the last time it wasn't on its way to the lever, and where round the wheel: from there it sets off
    float hadAt = 0;
    Vec pushed;  // out of the other arm's way, the hand and the elbow
    float swung = 0;
    static Place* room() {
        static Place now[kArmBones];  // (one thread at a time comes here: the caller sees to it)
        return now;
    }
    void lay(Place c) const {
        Place* now = room();
        for (int i = 0; i < n; i++) now[i] = (up[i] < 0 ? c : now[up[i]]) * base[i];
    }
    // H: where its hand holds the rim. SHARE of the way from where the game has it (1: all). COLLAR: the collarbone as the game
    // has it. HIS: the game's own hand.
    Plan plan(const Ring& ring, const Hand& h, float raised, const Tune& t, float share, Place collarbone, Place his) const {
        Plan p;
        if (!ok || !based || !handy || share <= 0 || !finite(collarbone.t) || !finite(his.t)) return p;
        Place* now = room();
        lay(collarbone);
        const float l1 = length(now[jf].t - now[iu].t), l2 = length(now[ih].t - now[jf].t);
        if (!(l1 > 0.05f && l1 < 1 && l2 > 0.05f && l2 < 1)) return p;
        const float way = smooth(h.way()), swivel = t.elbowRest + t.elbow * raised;
        // A long way to reach: the shoulder comes along, as far as a collarbone lets it
        p.collar = collarbone;
        {
            const Vec a = h.leg == Hand::BACK || h.leg == Hand::LEVER ? ring.knob : ring.point(h.moves ? h.from : h.at);
            const Vec at = h.moves ? mix(a, h.leg == Hand::THERE ? ring.knob : ring.point(h.aims), way) : a, sh = now[iu].t;
            const float need = length(at - sh) - 0.075f * big - 0.955f * (l1 + l2), soft = 0.03f;
            const float give = std::min(0.09f, need <= -soft ? 0.f : need >= soft ? need : (need + soft) * (need + soft) / (4 * soft)) * share;
            const Vec was = sh - p.collar.t;
            if (give > 0 && length(was) > 0.03f) {
                p.collar.q = unit(arc(unit(was), unit(was + unit(at - sh) * give)) * p.collar.q);
                lay(p.collar);
            }
        }
        const Vec sh = now[iu].t;
        Hold to;
        if (h.moves) {
            // (an arm turns the hand over by its forearm, and by the near way: not by any short cut there is from one turn to another)
            const Hold a = h.leg == Hand::BACK ? grabs(ring.knob, sh, l1, l2, swivel, t)
                         : h.leg == Hand::THERE && had.tube > 0 ? rolled(ring, had, h.from - hadAt, sh, l1, l2, swivel)
                                                                : holds(ring, h.from, sh, l1, l2, swivel, t);
            const Hold b = h.leg == Hand::THERE ? grabs(ring.knob, sh, l1, l2, swivel, t) : holds(ring, h.aims, sh, l1, l2, swivel, t);
            to = b, to.hand.t = mix(a.hand.t, b.hand.t, way);
            if (h.leg == Hand::RIM) {
                // (off the rim the way the back of the hand is, and towards him)
                const Vec off = ring.w.axis * 0.8f - mix(turn(a.hand.q, palm), turn(b.hand.q, palm), way) * 0.5f;
                if (h.above) to.hand.t = holds(ring, h.from + (h.aims - h.from) * way, sh, l1, l2, swivel, t).hand.t;
                to.hand.t = to.hand.t + off * (h.lifted() * t.lift);
            } else {
                // (round the outside of the rim, and before it if it was on the other side)
                const float over = Hands::inward(k, h.leg == Hand::THERE ? h.from : h.aims);
                const Vec off = ring.w.axis * (0.03f + 0.08f * smooth((over - 50 * kDeg) / (70 * kDeg))) + ring.w.right() * (k ? 0.03f : -0.03f);
                to.hand.t = to.hand.t + off * std::sin(kPi * way);
            }
            to.slant = a.slant + (b.slant - a.slant) * way, to.twist = a.twist + (b.twist - a.twist) * way;
            to.tube = a.tube + (b.tube - a.tube) * way, to.forward = a.forward + (b.forward - a.forward) * way, to.off = a.off + (b.off - a.off) * way;
            Vec pole;
            const Lie f(k, unit(to.hand.t - elbowOf(k, sh, to.hand.t, l1, l2, swivel, &pole)), hingeOf(pole, unit(to.hand.t - sh, {0, 1, 0})));
            to.hand.q = straight(f, to.twist) * mix(a.bend, b.bend, way);
            p.off = smooth(std::min(h.way() / 0.45f, (1 - h.way()) / 0.6f));
        } else {
            to = h.leg == Hand::LEVER ? grabs(ring.knob, sh, l1, l2, swivel, t) : holds(ring, h.at, sh, l1, l2, swivel, t);
        }
        p.leaves = h.leg == Hand::THERE, p.at = h.moves ? h.from + (h.aims - h.from) * way : h.at;
        if (share < 1) to.hand = mix(his, to.hand, share);
        p.shoulder = sh, p.l1 = l1, p.l2 = l2, p.swivel = swivel, p.to = to, p.shut = h.shut, p.share = share, p.ok = true;
        return p;
    }

    // Two arms don't go through each other. Where the one that is UPPER passes over the other it is higher by as much as
    // both are thick: a hand on its way goes further up, or down, and the elbows make room too. AXIS: the wheel's
    static void apart(Arm arm[2], Plan p[2], Vec axis, int upper, float dt) {
        if (!p[0].ok || !p[1].ok) return;
        const Plan was[2] = {p[0], p[1]};
        makeRoom(arm, p, axis, upper);
        // (they begin to make room, and come back, in a few hundredths of a second)
        const float soon = 1 - std::exp(-dt / 0.03f);
        for (int k = 0; k < 2; k++) {
            arm[k].pushed = mix(arm[k].pushed, p[k].to.hand.t - was[k].to.hand.t, soon);
            arm[k].swung += (p[k].swivel - was[k].swivel - arm[k].swung) * soon;
            p[k].to.hand.t = was[k].to.hand.t + arm[k].pushed * std::min(1.f, p[k].off * 3);
            p[k].swivel = was[k].swivel + arm[k].swung;
        }
    }
    static void makeRoom(const Arm arm[2], Plan p[2], Vec axis, int upper) {
        static const float kThick[3] = {0.043f, 0.028f, 0.045f};  // half an arm at the elbow, at the wrist, and a hand, m
        const Vec high = unit(axis + Vec{0, 0, 1});
        for (int round = 0; round < 2; round++) {
            Vec at[2][3];  // elbow, wrist, knuckles
            for (int k = 0; k < 2; k++) {
                const Place& hand = p[k].to.hand;
                at[k][0] = elbowOf(k, p[k].shoulder, hand.t, p[k].l1, p[k].l2, p[k].swivel), at[k][1] = hand.t;
                at[k][2] = hand.t + turn(hand.q, arm[k].along * (arm[k].knuckles * 1.15f) + arm[k].palm * 0.015f);
            }
            const int u = upper, l = 1 - upper;
            float worst = 0, su = 0, sl = 0;
            for (int i = 0; i <= 12; i++) {
                const float s = float(i) / 6;  // 0 .. 1 along the forearm, 1 .. 2 along the hand
                const int a = std::min(int(s), 1);
                const Vec q = mix(at[u][a], at[u][a + 1], s - float(a));
                const float thick = kThick[a] + (kThick[a + 1] - kThick[a]) * (s - float(a));
                for (int b = 0; b < 2; b++) {
                    // The nearest place on the other, seen from above
                    const Vec d = beside(at[l][b + 1] - at[l][b], high), v = beside(q - at[l][b], high);
                    const float f = std::clamp(dot(v, d) / std::max(dot(d, d), 1e-6f), 0.f, 1.f);
                    const float away = length(v - d * f), is = dot(q - mix(at[l][b], at[l][b + 1], f), high);
                    const float need = thick + kThick[b] + (kThick[b + 1] - kThick[b]) * f + 0.01f;
                    const float lack = smooth(1 - (away - 0.02f) / 0.11f) * (need - is);
                    if (lack > worst) worst = lack, su = s, sl = float(b) + f;
                }
            }
            if (worst <= 1e-4f) return;
            worst = std::min(worst, 0.16f);
            // Who can give way: the hand that is on its way all of it, and the elbows the more the nearer to them it is
            const float fu = p[u].off, fl = p[l].off * (1 - fu), left = worst * (1 - fu - fl);
            p[u].to.hand.t = p[u].to.hand.t + high * (worst * fu / std::clamp(su, 0.5f, 1.f));
            p[l].to.hand.t = p[l].to.hand.t - high * (worst * fl / std::clamp(sl, 0.5f, 1.f));
            p[u].swivel += std::min(left * (1 - std::min(su, 1.f)) / 0.14f, 0.35f);
            p[l].swivel -= std::min(left * (1 - std::min(sl, 1.f)) / 0.14f, 0.35f);
            for (int k = 0; k < 2; k++) p[k].swivel = std::clamp(p[k].swivel, -15 * kDeg, 110 * kDeg);
        }
    }

    // Puts the arm there. False: not done.
    bool put(const Bones& s, const Plan& p, const Tune& t) {
        if (!p.ok) return false;
        if (!p.leaves) had = p.to, hadAt = p.at;
        Place* now = room();
        lay(p.collar);
        const float l1 = p.l1, l2 = p.l2, share = p.share;
        const Hold& to = p.to;
        const Vec sh = now[iu].t, el = now[jf].t, wr = now[ih].t;
        Vec pole;
        const Vec elbow = elbowOf(k, sh, to.hand.t, l1, l2, p.swivel, &pole), dir = unit(to.hand.t - sh, {0, 1, 0});
        const Vec fore1 = unit(to.hand.t - elbow), wrist = elbow + fore1 * l2, upper1 = unit(elbow - sh);
        shorts = length(to.hand.t - wrist);
        // The upper arm and the forearm turn with the elbow's own hinge, or the skin would be wrung there
        const Vec upper0 = unit(el - sh), fore0 = unit(wr - el), n1 = hingeOf(pole, dir);
        Vec n0 = cross(upper0, fore0);
        if (length(n0) > 0.2f) n0 = unit(n0), hinge = turn(conj(now[iu].q), n0), hinged = true;
        else if (hinged) n0 = turn(now[iu].q, hinge);
        else n0 = turn(conj(arc(upper0, upper1)), n1);
        const Quat qu = frames(upper0, unit(beside(n0, upper0)), upper1, unit(beside(n1, upper1)));
        const Quat qf = frames(fore0, unit(beside(n0, fore0)), fore1, unit(beside(n1, fore1)));
        // How much more the forearm is twisted than the game has it
        const float had = twistOf(now[ih].q, Lie(k, fore0, unit(beside(n0, fore0))), 30 * kDeg);
        twisted = twistOf(to.hand.q, Lie(k, fore1, unit(beside(n1, fore1))), to.twist);
        const float twist = (twisted - had) * (k ? -1.f : 1.f);
        Tune round = t;
        round.tube = to.tube, round.forward = to.forward, round.off = to.off;
        Fist f;
        fist(round, p.shut, to.slant, f);
        for (int i = 0; i < n; i++) {
            Place b = now[i];
            if (part[i] == BESIDE) {  // the shoulder's helpers: by how far along the arm they are
                const float much = std::clamp(0.5f + 2 * dot(b.t - sh, upper0) / l1, 0.f, 1.f);
                const Quat q = mix(Quat{}, qu, much);
                b = {q * b.q, sh + turn(q, b.t - sh)};
            } else if (part[i] == UPPER) {
                b = {qu * b.q, sh + turn(qu, b.t - sh)};
            } else if (part[i] == FORE) {
                b = {qf * b.q, elbow + turn(qf, b.t - el)};
                if (i != jf) {
                    const Quat q = about(fore1, twist * 0.85f * std::clamp(dot(b.t - elbow, fore1) / l2, 0.f, 1.f));
                    b = {q * b.q, elbow + turn(q, b.t - elbow)};
                }
            } else {
                Place in = open[i];
                if (const int g = goes[i]; g >= 0) in = {f.q[g] * in.q, f.to[g] + turn(f.q[g], in.t - f.from[g])};
                b = Place{to.hand.q, wrist} * in;
            }
            b.q = unit(b.q);
            now[i] = b;
            if (!finite(b.t) || !std::isfinite(b.q.w + b.q.x + b.q.y + b.q.z)) return false;
        }
        for (int i = 0; i < n; i++)
            Bones::write(s.object(bone[i]), share >= 1 ? now[i] : mix(Bones::read(s.object(bone[i])), now[i], share));
        Bones::write(s.object(collar), p.collar);
        if (above >= 0) Bones::write(s.local(collar), inverse(Bones::read(s.object(above))) * p.collar);
        for (int i = 0; i < n; i++)
            Bones::write(s.local(bone[i]), inverse(Bones::read(s.object(parent[i]))) * Bones::read(s.object(bone[i])));
        return true;
    }

    // One arm by itself
    bool pose(const Bones& s, const Ring& ring, const Hand& h, float raised, const Tune& t, float share, Place collarbone, Place his) {
        return put(s, plan(ring, h, raised, t, share, collarbone, his), t);
    }

    // Not to be seen: all of it, from the shoulder on, is a speck inside his chest. The game poses every bone afresh on its
    // next pass, size and all, so nothing has to be put back. Can be done again on what it left.
    bool hide(const Bones& s) const {
        if (!ok) return false;
        const Place c = Bones::read(s.object(collar));
        if (!finite(c.t) || length(c.t) > 3) return false;
        for (int i = 0; i < n; i++) {
            if (part[i] == BESIDE) continue;
            uint8_t* o = s.object(bone[i]);
            Place p = Bones::read(o);
            p.t = c.t;
            Bones::write(o, p), Bones::shrink(o, kSpeck);
        }
        Place u = Bones::read(s.local(upper));  // (and what is worked out from its parent's place later is there too)
        u.t = {};
        Bones::write(s.local(upper), u), Bones::shrink(s.local(upper), kSpeck);
        return true;
    }
    bool hidden(const Bones& s) const {
        return length(Bones::read(s.object(hand)).t - Bones::read(s.object(collar)).t) < 1e-3f;
    }
    static constexpr float kSpeck = 0.001f;  // (not nothing: the game may divide by it)
};

}  // namespace steerfx
