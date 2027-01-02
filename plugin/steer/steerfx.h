// The steering wheel's rule, and the two hands on it: plain sums, nothing of the game or of Windows (MIT licence).
// ViceSteer.cpp gives it the game's wheel and the driver's bones; steer/test/rule_test.cpp runs it without a game.
// The same file is in ViceSteering and in ViceUnleashed: change both.
//
// Rim       the angle the wheel is turned to. The game turns it 135 degrees each way in a car; a real one goes 450. So
//           the game's own angle is stretched, and the wheel turns as fast as a driver would turn it there: unhurried on
//           a road, quick to park, very quick to catch a slide, and by itself back to the middle.
// Hands     who holds the rim where. A hand that holds it goes round with it. One that gets to the end of its reach lets
//           go and takes the rim again further round, over the other arm, the other hand holding meanwhile.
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
// ends (Markkula and others). In a slide and out of a corner the wheel is let run through the hands.
// A drifter filmed in his car (20 s of it, measured frame by frame): half of the time the wheel all but stands still, nine
// tenths of it goes slower than 270 degrees a second, and it is thrown across at 400 to 600. The hand on the lever's side
// lies open at its place and the wheel runs through it. The other one throws it, lets go and waits for it.
struct Tune {
    float lock = 450 * kDeg;    // the wheel, each way: half of 900
    float calm = 300 * kDeg;    // how fast he turns it, a second: a little further,
    float brisk = 440 * kDeg;   // a long way, as in a hairpin or to park,
    float slide = 560 * kDeg;   // and to catch a slide
    float back = 440 * kDeg;    // and it runs back to the middle by itself, once the car rolls
    float quickness = 7.5f;      // how soon it is under way and there, 1/s (a movement takes about 5 of these)
    float grip = 1;             // 1: no more lock than the tyres have a use for at that speed. 0: always all of it
    float life = 1.2f * kDeg;   // the small corrections on a straight
    // The hands, as a driver's filmed from his own eyes: on a straight at a quarter to eleven and a quarter past one. One goes
    // with the rim right across to the other side, the other lets go low at its own side and takes the rim again where the
    // end of the turn will have it back at its place.
    float over = 205 * kDeg;    // a hand goes this far up and over from the wheel's side (9 and 3 o'clock),
    float under = 20 * kDeg;    // and this far down if there is a long way to go yet,
    float low = 75 * kDeg;      // and this far at the most
    float takeOver = 180 * kDeg;  // letting go it takes the rim again at the furthest here: reaching across,
    float takeUnder = 45 * kDeg;  // or here at its own side, this far down
    float move = 0.42f;         // how long that takes at the most, s
    float quick = 0.28f;        // and at the least, with the wheel spinning
    float lift = 0.06f;         // the hand comes off the rim by this much on the way, m
    float settle = 0.35f;       // the wheel (nearly) still for this long: a hand far from its place goes back to it, s
    float rest = 42 * kDeg;     // where the hands are on a straight, this far to each side of the top
    float loose = 0;            // 1: the wheel runs through both hands on its way back. 0: they take it back
    float guide = 0.75f;        // in a slide the spinning rim runs through the hands at their places. 0: they stay on it
    float steady = 8 * kDeg;    // and the wheel stands still for less than this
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
        for (float* m : {&t.lift, &t.radius, &t.tube, &t.up, &t.right, &t.out, &t.closer, &t.forward, &t.off})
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
    float runs = 0;           // 0 .. 1: it runs through his hands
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
        const float rate = std::fabs(speed);
        const bool free_ = on && v > 3 && ((home && std::fabs(at) > 130 * kDeg && rate > 240 * kDeg) || (slide > 0.4f && rate > 300 * kDeg));
        const bool stays = on && ((home && rate > 90 * kDeg) || (slide > 0.4f && rate > 150 * kDeg));  // (begun it goes on a little longer)
        runs = std::clamp(runs + (free_ ? dt / 0.16f : stays ? 0.f : -dt / 0.22f), 0.f, 1.f);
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

// Hand 0 is the left one, 1 the right one. INWARD is how far a hand is from the wheel's side, its 9 or 3 o'clock, towards
// the top and over: 90 degrees at the top, 180 at the other side.
struct Hand {
    float home = 0;         // where it rests, round from the top
    float at = 0;           // where it is
    bool moves = false;     // off the rim, on its way from one place on it to another. Both go round with the rim
    float from = 0, to = 0, gone = 0, takes = 1;
    float wide = 1, rides = 1;  // 0 a step along the rim .. 1 right across; and how much the place it is bound for goes round with the rim
    float rise = 1;         // how high it goes on the way: over the other arm, or under it
    bool waits = false;     // the rim runs through it until it turns more slowly
    float shut = 1;         // 0 the hand is open .. 1 its fingers are round the rim
    float way() const { return moves ? std::clamp(gone / takes, 0.f, 1.f) : 0.f; }
    float lifted() const { return moves ? std::sin(kPi * way()) * (0.12f + 0.88f * wide) * rise : 0.f; }  // 0 on the rim .. 1 furthest off it
};

struct Hands {
    Hand hand[2];
    float rim = 0, still = 0;
    int upper = 1;            // the one that reached over the other arm last
    float raise[2] = {0, 0};  // 0 .. 1.5: that arm reaches over to the other side, its elbow up
    float open[2] = {0, 0};   // 0 .. 1: the rim runs through that hand
    bool fresh = true;
    uint32_t taken = 0, slipped = 0;  // for the log: times one took the rim again; frames the rim ran through one

    static float side(int k) { return k == 0 ? 1.f : -1.f; }
    static float base(int k) { return k == 0 ? -90 * kDeg : 90 * kDeg; }
    static float inward(int k, float at) { return (at - base(k)) * side(k); }
    static float outAt(int k, float in) { return base(k) + in * side(k); }
    // Where it is, or is on its way
    float where(int k) const {
        const Hand& h = hand[k];
        return h.moves ? h.from + (h.to - h.from) * smooth(h.way()) : h.at;
    }

    void rest(float left, float right) {
        for (int k = 0; k < 2; k++) {
            const float was = hand[k].home;
            hand[k].home = k ? right : left;
            if (fresh) hand[k].at = hand[k].home, hand[k].moves = false;
            else if (!hand[k].moves && std::fabs(hand[k].at - was) < 0.02f) hand[k].at = hand[k].home;
        }
    }
    void reset() { *this = Hands(); }

    // ON: which hands hold the wheel (the other is at the gears, at the window, on the phone). BOUND, RUNS, SLID: the rim's
    void step(float now, float dt, const Tune& t, const bool on[2], const Bound& bound = {}, float runs = 0, float slid = 0) {
        dt = std::clamp(dt, 0.f, 0.1f);
        if (fresh) fresh = false, rim = now;
        const float by = now - rim, speed = dt > 0 ? by / dt : 0, rate = std::fabs(speed);
        rim = now;
        still = rate < 45 * kDeg ? still + dt : 0;
        const bool alone = on[0] != on[1], slides = slid > 0.4f;
        const float low = t.low + (alone ? 15 * kDeg : 0);
        for (int k = 0; k < 2; k++) {
            Hand& h = hand[k];
            // In a slide the wheel is thrown and spins by itself. Both hands stay on their own sides: each goes with the rim
            // while that is slow, and lets it run through when it spins or the hand is at the end of its reach there
            const float in = inward(k, h.at) - inward(k, h.home), spins = (k ? 240 : 320) * kDeg;
            const bool ends = speed * side(k) > 0 ? in > 40 * kDeg : in < -75 * kDeg;
            if (!slides || !on[k]) h.waits = false;
            else if (!h.moves && (rate > spins || (ends && rate > 30 * kDeg))) h.waits = true;
            else if (rate < 0.5f * spins && !ends) h.waits = false;
            open[k] += (std::max(runs * t.loose, h.waits ? t.guide : 0.f) - open[k]) * (1 - std::exp(-dt / 0.05f));
        }
        const float over = t.over + (alone ? 15 * kDeg : 0);
        for (int k = 0; k < 2; k++) {
            Hand& h = hand[k];
            if (!on[k]) {  // (it comes back to where it rests)
                h.moves = false, h.at = h.home, h.shut = 1;
                continue;
            }
            if (h.moves) {
                h.from += by, h.to += by * h.rides, h.gone += dt;
                // (the rim goes on further than he thought, or not as far: he takes it where he can reach it)
                const float in = inward(k, h.to + bound.after(h.takes - h.gone) * h.rides), can = std::clamp(in, -low, t.takeOver);
                if (in != can) h.to += (can - in) * side(k) * (1 - std::exp(-dt / 0.05f));
                if (h.gone >= h.takes) h.moves = false, h.at = h.to, taken++;
            } else {
                // The rim runs through an open hand, which is back at its place meanwhile
                // (and at the end of his reach it begins to slip through a closed one, and doesn't stop that one dead)
                const float in = inward(k, h.at), past = by * side(k) > 0 ? in - over : -in - low;
                h.at += by * (1 - open[k]) * (1 - smooth(past / (20 * kDeg)));
                if (past > 0 && by != 0) slipped++;
                if (open[k] > 0) {
                    const float go = (h.home - h.at) * (1 - std::exp(-dt / 0.2f)) * open[k];
                    h.at += std::clamp(go, -600 * kDeg * dt, 600 * kDeg * dt);
                }
            }
            // (on its way a hand is half open, as a hand is that does nothing; for a step along the rim it hardly opens)
            const float want = h.moves ? (h.way() < 0.72f ? 0.85f - 0.5f * h.wide : 0.85f) : 1 - 0.15f * open[k];
            h.shut += (want - h.shut) * (1 - std::exp(-dt / 0.05f));
        }
        // One hand at a time, the one that is furthest past its reach first. The quicker it goes the sooner he sees it coming
        const float pace = std::max(rate, std::fabs(bound.after(0.3f)) / 0.3f);
        const float takes = std::clamp(90 * kDeg / std::max(pace, 1e-3f), t.quick, t.move);
        const float there = bound.after(takes), soon = bound.after(0.05f), margin = bound.after(takes + 0.04f);
        const float rest = bound.left - there;  // what is left to turn once it has the rim again
        int go = -1;
        float worst = 0, to = 0;
        for (int k = 0; k < 2; k++) {
            const int o = 1 - k;
            if (!on[k] || hand[k].moves || (on[o] && hand[o].moves)) continue;
            const float in = inward(k, hand[k].at), goes = speed * side(k), next = in + soon * side(k);
            float past = 0, at = hand[k].home;
            if (slides) {  // (only one that is on the other side of the wheel, or low down, comes back to its place)
                past = std::max(in - 120 * kDeg, -in - 50 * kDeg);
            } else {
                if (goes > 0) past = next - over;
                if (goes < 0) {
                    // Down at its own side: with little left to turn it goes along, or else he lets go in good time
                    past = std::max(-next - low, in + bound.left * side(k) < -low ? -next - t.under : 0.f);
                    // And the other one is nearly as far over as it goes: this one has to be there to take the rim from it, unless
                    // where it is it can go on until that one is back
                    const float until = over - inward(o, hand[o].at), goesOn = margin * side(o);
                    if (on[o] && in < 100 * kDeg && in - std::max(0.f, until) - goesOn < -low) past = std::max(past, goesOn - until);
                }
                // He takes it where the end of the turn will have his hand back at its place: reaching across for a long pull,
                // over the other arm, which is further across by then
                float in_ = std::clamp(inward(k, hand[k].home - rest), -t.takeUnder, t.takeOver);
                if (on[o] && in_ > 90 * kDeg) in_ = std::clamp(std::min(over, inward(o, hand[o].at + there)) - 45 * kDeg, 90 * kDeg, in_);
                at = outAt(k, in_);
            }
            if (!(past > 0) || (go >= 0 && past <= worst)) continue;
            at = clear(k, at, there, on[o]);
            if (std::fabs(at - hand[k].at - (slides ? 0 : there)) >= kWorth) go = k, worst = past, to = at;  // (not to the very place it is at)
        }
        if (go >= 0) {
            send(go, to, takes, there, slides ? 0.f : 1.f);
        } else if (still > t.settle) {
            // The one that is further from its place first, or it would be in the other's way
            const bool straight = std::fabs(now) < 15 * kDeg;
            const auto away = [&](int k) { return on[k] ? std::fabs(hand[k].at - hand[k].home) : 0.f; };
            const int k = away(1) > away(0) ? 1 : 0;
            if (away(k) >= (straight ? 14 : 72) * kDeg && (straight || away(k) > 150 * kDeg || still > 2 * t.settle) && !hand[k].moves &&
                !(on[1 - k] && hand[1 - k].moves)) {
                to = clear(k, hand[k].home, 0, on[1 - k]);
                if (std::fabs(to - hand[k].at) >= 10 * kDeg) send(k, to, t.move * 1.15f, 0, 1);
            }
        }
        // Two hands aren't in one place: the one that the rim runs through gives way, or the one that is further over
        if (on[0] && on[1] && !hand[0].moves && !hand[1].moves) {
            const float d = std::remainder(hand[1].at - hand[0].at, 2 * kPi), gap = kApart - std::fabs(d);
            if (gap > 0) {
                const float go_ = std::min(gap, 400 * kDeg * dt + 1e-4f) * (d < 0 ? -1.f : 1.f);
                const int k = std::fabs(open[0] - open[1]) > 0.3f ? (open[1] > open[0] ? 1 : 0)
                              : inward(0, hand[0].at) > inward(1, hand[1].at) ? 0 : 1;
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
    static constexpr float kApart = 48 * kDeg;  // a hand is 9 cm wide, and that is 15 cm of the rim
    static constexpr float kWorth = 35 * kDeg;
    // TO, or beside where the other one will be once the rim has gone on by BY
    float clear(int k, float to, float by, bool other) const {
        if (!other) return to;
        const int o = 1 - k;
        const float d = std::remainder(to - hand[o].at - by * (1 - open[o]), 2 * kPi);
        return std::fabs(d) < kApart ? to + (k ? kApart : -kApart) - d : to;
    }
    // To: where round the wheel it is to take the rim, which goes on by BY until then
    void send(int k, float to, float takes, float by, float rides) {
        Hand& h = hand[k];
        h.moves = true, h.from = h.at, h.rides = rides, h.to = to - by * rides, h.gone = 0, h.takes = std::max(takes, 0.02f);
        h.wide = smooth((std::fabs(to - h.at - by) - 10 * kDeg) / (70 * kDeg));
        // (reaching across it goes over the other arm, and under it when it comes back from there)
        const float was = inward(k, h.at), is = inward(k, to), other = inward(1 - k, hand[1 - k].at);
        if (is > was + 20 * kDeg) upper = k;
        else if (was > 90 * kDeg) upper = 1 - k;
        h.rise = other > 90 * kDeg && (was > 90 * kDeg || is > 60 * kDeg) ? (upper == k ? 1.6f : 0.6f) : 1;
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
        Vec pole;
        const Lie f(k, unit(wrist - elbowOf(k, sh, wrist, l1, l2, swivel, &pole)), hingeOf(pole, unit(wrist - sh, {0, 1, 0})));
        // (the further over the more it is twisted, and a higher elbow takes that off again)
        const float about_ = 10 * kDeg + 0.9f * Hands::inward(k, at) - swivel;
        h.twist = twistOf(h.hand.q, f, about_), h.bend = conj(straight(f, h.twist)) * h.hand.q;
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

    // Puts the arm so that its hand holds the rim as H says, SHARE of the way from where the game has it (1: all).
    // COLLAR: the collarbone as the game has it. HIS: the game's own hand. False: not done.
    bool pose(const Bones& s, const Ring& ring, const Hand& h, float loose, float raised, const Tune& t, float share, Place collarbone, Place his) {
        if (!ok || !based || !handy || share <= 0 || !finite(collarbone.t) || !finite(his.t)) return false;
        static Place now[kArmBones];  // (one thread at a time comes here: the caller sees to it)
        const auto lay = [&](Place c) { for (int i = 0; i < n; i++) now[i] = (up[i] < 0 ? c : now[up[i]]) * base[i]; };
        lay(collarbone);
        const float l1 = length(now[jf].t - now[iu].t), l2 = length(now[ih].t - now[jf].t);
        if (!(l1 > 0.05f && l1 < 1 && l2 > 0.05f && l2 < 1)) return false;
        const float way = smooth(h.way()), swivel = t.elbowRest + t.elbow * raised;
        // A long way to reach: the shoulder comes along, as far as a collarbone lets it
        Place c = collarbone;
        {
            const Vec at = h.moves ? mix(ring.point(h.from), ring.point(h.to), way) : ring.point(h.at), sh = now[iu].t;
            const float need = length(at - sh) - 0.075f * big - 0.955f * (l1 + l2), soft = 0.03f;
            const float give = std::min(0.09f, need <= -soft ? 0.f : need >= soft ? need : (need + soft) * (need + soft) / (4 * soft)) * share;
            const Vec was = sh - c.t;
            if (give > 0 && length(was) > 0.03f) {
                c.q = unit(arc(unit(was), unit(was + unit(at - sh) * give)) * c.q);
                lay(c);
            }
        }
        const Vec sh = now[iu].t, el = now[jf].t, wr = now[ih].t;
        Hold to;
        if (h.moves) {
            // (an arm turns the hand over by its forearm, and by the near way: not by any short cut there is from one turn to another)
            const Hold a = holds(ring, h.from, sh, l1, l2, swivel, t), b = holds(ring, h.to, sh, l1, l2, swivel, t);
            // (off the rim the way the back of the hand is, and towards him)
            const Vec off = ring.w.axis * 0.8f - mix(turn(a.hand.q, palm), turn(b.hand.q, palm), way) * 0.5f;
            to.hand.t = mix(a.hand.t, b.hand.t, way) + off * (h.lifted() * t.lift);
            to.slant = a.slant + (b.slant - a.slant) * way, to.twist = a.twist + (b.twist - a.twist) * way;
            Vec pole;
            const Lie f(k, unit(to.hand.t - elbowOf(k, sh, to.hand.t, l1, l2, swivel, &pole)), hingeOf(pole, unit(to.hand.t - sh, {0, 1, 0})));
            to.hand.q = straight(f, to.twist) * mix(a.bend, b.bend, way);
        } else {
            to = holds(ring, h.at, sh, l1, l2, swivel, t);
            to.hand.t = to.hand.t - turn(to.hand.q, palm) * (0.004f * loose);  // (the rim running through it, a little off it)
        }
        if (share < 1) to.hand = mix(his, to.hand, share);
        Vec pole;
        const Vec elbow = elbowOf(k, sh, to.hand.t, l1, l2, swivel, &pole), dir = unit(to.hand.t - sh, {0, 1, 0});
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
        Fist f;
        fist(t, h.shut, to.slant, f);
        for (int i = 0; i < n; i++) {
            Place p = now[i];
            if (part[i] == BESIDE) {  // the shoulder's helpers: by how far along the arm they are
                const float much = std::clamp(0.5f + 2 * dot(p.t - sh, upper0) / l1, 0.f, 1.f);
                const Quat q = mix(Quat{}, qu, much);
                p = {q * p.q, sh + turn(q, p.t - sh)};
            } else if (part[i] == UPPER) {
                p = {qu * p.q, sh + turn(qu, p.t - sh)};
            } else if (part[i] == FORE) {
                p = {qf * p.q, elbow + turn(qf, p.t - el)};
                if (i != jf) {
                    const Quat q = about(fore1, twist * 0.85f * std::clamp(dot(p.t - elbow, fore1) / l2, 0.f, 1.f));
                    p = {q * p.q, elbow + turn(q, p.t - elbow)};
                }
            } else {
                Place in = open[i];
                if (const int g = goes[i]; g >= 0) in = {f.q[g] * in.q, f.to[g] + turn(f.q[g], in.t - f.from[g])};
                p = Place{to.hand.q, wrist} * in;
            }
            p.q = unit(p.q);
            now[i] = p;
            if (!finite(p.t) || !std::isfinite(p.q.w + p.q.x + p.q.y + p.q.z)) return false;
        }
        for (int i = 0; i < n; i++)
            Bones::write(s.object(bone[i]), share >= 1 ? now[i] : mix(Bones::read(s.object(bone[i])), now[i], share));
        Bones::write(s.object(collar), c);
        if (above >= 0) Bones::write(s.local(collar), inverse(Bones::read(s.object(above))) * c);
        for (int i = 0; i < n; i++)
            Bones::write(s.local(bone[i]), inverse(Bones::read(s.object(parent[i]))) * Bones::read(s.object(bone[i])));
        return true;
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
