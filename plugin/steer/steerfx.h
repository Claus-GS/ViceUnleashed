// The steering wheel's rule, and the two hands on it: plain sums, nothing of the game or of Windows (MIT licence).
// ViceSteer.cpp gives it the game's wheel and the driver's bones; steer/test/rule_test.cpp runs it without a game.
// The same file is in ViceSteering and in ViceUnleashed: change both.
//
// Rim       the angle the wheel is turned to. The game turns it 135 degrees each way in a car; a real one goes 450. So
//           the game's own angle is stretched, and the wheel turns as fast as a driver would turn it there: unhurried on
//           a road, quick to park, very quick to catch a slide, and by itself back to the middle.
// Hands     who holds the rim where. A hand that holds it goes round with it. One that gets to the end of its reach lets
//           go and takes the rim again further round, over the other arm, the other hand holding meanwhile. While the
//           wheel runs by itself it runs through both.
// Rounds    where the wheel's middle truly is, from the way the fingers of the game's own hand go round with it.
// pose()    the driver's arms, so that his hands are there: shoulder and elbow bent, the forearm's twist shared out.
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
    float over = 145 * kDeg;    // a hand goes this far up and over from the wheel's side (9 and 3 o'clock),
    float under = 65 * kDeg;    // and this far down
    float takeOver = 95 * kDeg;   // letting go it takes the rim again here: reaching over the top,
    float takeUnder = 5 * kDeg;   // or back at its own side, this far down
    float move = 0.45f;         // how long that takes at the most, s
    float quick = 0.34f;        // and at the least, with the wheel spinning
    float lift = 0.06f;         // the hand comes off the rim by this much on the way, m
    float wrist = 80 * kDeg;    // a hand turns with the rim up to about here, and then the rim turns in it
    float settle = 0.5f;        // the wheel still for this long: a hand far from its place goes back to it, s
    float guide = 0.85f;        // in a slide the right hand lies open and the rim runs through it. 0: it works like the left
    float steady = 8 * kDeg;    // and the wheel stands still for less than this
    float up = 0, right = 0, out = 0;  // the middle the hands go round moved up and to the right, and they further out, m
    float elbow = 35 * kDeg;    // arms crossed: the upper one's elbow comes up by this much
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
        float fast = t.calm + (t.brisk - t.calm) * smooth((std::fabs(way) - 90 * kDeg) / (220 * kDeg));
        fast *= 1 - 0.3f * smooth((v - 14) / 20);  // (gently on a fast road)
        if (home) fast = std::max(fast, t.back * smooth(v / 6));
        fast += (t.slide - fast) * slide;
        if (!on) fast = t.slide;
        // A movement that gathers way and dies away: never past where it is going
        const float w = t.quickness * (1 + 0.6f * slide);
        for (float left = dt; left > 1e-6f;) {
            const float h = std::min(left, 0.004f);
            const float next = std::clamp(speed + (w * w * (want - at) - 2 * w * speed) * h, -fast, fast);
            // (arms have to get it going: that takes a tenth of a second or so. To slow it down they are three times as quick)
            const float gain = std::max(fast, t.calm) / 0.18f * h, lose = gain * 3;
            speed = std::clamp(next, speed - (speed > 0 ? lose : gain), speed + (speed < 0 ? lose : gain));
            at += speed * h, left -= h;
        }
        left = want - at;
        const float rate = std::fabs(speed);
        const bool free_ = on && v > 3 && ((home && std::fabs(at) > 130 * kDeg && rate > 240 * kDeg) || (slide > 0.4f && rate > 300 * kDeg));
        const bool stays = on && ((home && rate > 90 * kDeg) || (slide > 0.4f && rate > 150 * kDeg));  // (begun it goes on a little longer)
        runs = std::clamp(runs + (free_ ? dt / 0.16f : stays ? 0.f : -dt / 0.22f), 0.f, 1.f);
        return at;
    }
    bool rests(float game) const { return fresh || std::fabs(at - game) < 0.02f; }
};

// ---- the hands ------------------------------------------------------------------------------------------------------

// Hand 0 is the left one, 1 the right one. INWARD is how far a hand is from the wheel's side, its 9 or 3 o'clock, towards
// the top and over.
struct Hand {
    float home = 0;         // where it rests, round from the top
    float at = 0;           // where it is
    bool moves = false;     // off the rim, on its way to TO
    float from = 0, to = 0, gone = 0, takes = 1, set = 0;  // SET: how fast the rim went as it let go
    float way() const { return moves ? std::clamp(gone / takes, 0.f, 1.f) : 0.f; }
    float lifted() const { return moves ? std::sin(kPi * way()) : 0.f; }  // 0 on the rim .. 1 furthest off it
    // It goes back across the wheel's face, not round the rim: how much nearer the middle
    float across() const { return lifted() * std::min(0.4f, 0.4f * std::fabs(to - from) / (150 * kDeg)); }
};

struct Hands {
    Hand hand[2];
    float rim = 0, still = 0;
    int upper = 1;      // the one that let go last: it goes over the other arm
    float raise[2] = {0, 0};  // 0 .. 1: that arm is across the other, and over it
    float open[2] = {0, 0};   // 0 .. 1: the rim runs through that hand
    bool fresh = true;
    uint32_t taken = 0, slipped = 0;  // for the log: times one took the rim again; frames the rim ran through one

    static float side(int k) { return k == 0 ? 1.f : -1.f; }
    static float base(int k) { return k == 0 ? -90 * kDeg : 90 * kDeg; }
    float inward(int k, float at) const { return (at - base(k)) * side(k); }
    float outAt(int k, float in) const { return base(k) + in * side(k); }

    void rest(float left, float right) {
        for (int k = 0; k < 2; k++) {
            const float was = hand[k].home;
            hand[k].home = k ? right : left;
            if (fresh) hand[k].at = hand[k].home, hand[k].moves = false;
            else if (!hand[k].moves && std::fabs(hand[k].at - was) < 0.02f) hand[k].at = hand[k].home;
        }
    }
    void reset() { *this = Hands(); }

    // ON: which hands hold the wheel (the other is at the gears, at the window, on the phone). RUNS, LEFT, SLID: Rim's
    void step(float now, float dt, const Tune& t, const bool on[2], float runs = 0, float left = 0, float slid = 0) {
        dt = std::clamp(dt, 0.f, 0.1f);
        if (fresh) fresh = false, rim = now;
        const float by = now - rim, speed = dt > 0 ? by / dt : 0, rate = std::fabs(speed);
        rim = now;
        still = rate < 20 * kDeg ? still + dt : 0;
        for (int k = 0; k < 2; k++) open[k] = std::max(runs, k == 1 && on[0] ? t.guide * slid : 0.f);
        for (int k = 0; k < 2; k++) {
            Hand& h = hand[k];
            if (!on[k]) {  // (it comes back to where it rests)
                h.moves = false, h.at = h.home;
                continue;
            }
            if (!h.moves) {
                // The rim runs through an open hand, which is back at its place meanwhile
                // (and at the end of his reach it begins to slip through a closed one, and doesn't stop that one dead)
                const float in = inward(k, h.at), out = by * side(k) > 0 ? in - t.over : -in - t.under;
                h.at += by * (1 - open[k]) * (1 - smooth(out / (25 * kDeg)));
                if (open[k] > 0) {
                    const float go = (h.home - h.at) * (1 - std::exp(-dt / 0.2f)) * open[k];
                    h.at += std::clamp(go, -600 * kDeg * dt, 600 * kDeg * dt);
                }
                continue;
            }
            h.gone += dt;
            // It sets off as fast as the rim goes and comes in as fast, or it would jerk at both ends
            const float w = h.way(), w2 = w * w, w3 = w2 * w, most = std::fabs(h.to - h.from) + 20 * kDeg;
            const float a = std::clamp(h.set * h.takes, -most, most), b = std::clamp(speed * h.takes, -most, most);
            h.at = (2 * w3 - 3 * w2 + 1) * h.from + (w3 - 2 * w2 + w) * a + (3 * w2 - 2 * w3) * h.to + (w3 - w2) * b;
            if (h.gone >= h.takes) h.moves = false, h.at = h.to, taken++;
        }
        const bool alone = on[0] != on[1];
        const float more = alone ? 25 * kDeg : 0;
        // One hand at a time, the one that is furthest past its reach first. The quicker it goes the sooner he sees it
        // coming: what the rim does while the other is still on its way counts already.
        int go = -1;
        float worst = 0;
        for (int k = 0; k < 2; k++) {
            if (!on[k] || open[k] >= 0.5f || hand[k].moves || (on[1 - k] && hand[1 - k].moves)) continue;
            const float in = inward(k, hand[k].at), goes = speed * side(k);
            const float soon = in + std::clamp(goes * 0.05f, -25 * kDeg, 25 * kDeg);
            const float past = goes > 0 ? soon - t.over - more : goes < 0 ? -soon - t.under - more
                                                              : std::max(in - t.over - more, -in - t.under - more);
            if (past > (std::fabs(left) < 30 * kDeg ? 10 * kDeg : 0) && (go < 0 || past > worst)) go = k, worst = past;
        }
        if (go >= 0) {
            const float takes = std::clamp(rate > 1e-3f ? 90 * kDeg / rate : t.move, t.quick, t.move);
            // He takes it where his hand will be well placed once the turn is done: far over the top with a long way to
            // go, for a long pull, and near its own place towards the end
            const float by_ = speed * takes, rest = by_ * left > 0 ? left - std::clamp(by_, -std::fabs(left), std::fabs(left)) : left;
            const float in = std::clamp(inward(go, hand[go].home - rest), -t.takeUnder, t.takeOver + 20 * kDeg);
            send(go, outAt(go, in), takes, speed, on[1 - go]);
        } else if (still > t.settle) {
            for (int k = 0; k < 2; k++) {
                if (!on[k] || hand[k].moves || (on[1 - k] && hand[1 - k].moves)) continue;
                if (std::fabs(hand[k].at - hand[k].home) < (std::fabs(now) < 15 * kDeg ? 16 : 40) * kDeg) continue;
                send(k, hand[k].home, t.move * 1.3f, 0, on[1 - k]);
                break;
            }
        }
        // What an arm can't reach: the rim runs through that hand
        for (int k = 0; k < 2; k++) {
            if (!on[k] || hand[k].moves) continue;
            const float in = inward(k, hand[k].at), held = std::clamp(in, -t.under - more - 25 * kDeg, t.over + more + 12 * kDeg);
            if (held != in) hand[k].at = outAt(k, held), slipped++;
        }
        // Two hands aren't in one place
        if (on[0] && on[1] && !hand[0].moves && !hand[1].moves) {
            const float d = hand[1].at - hand[0].at, gap = kApart - std::fabs(d);
            if (gap > 0) {
                const float go_ = std::min(gap, 400 * kDeg * dt + 1e-4f) * (d < 0 ? -1.f : 1.f);
                const int k = inward(0, hand[0].at) > inward(1, hand[1].at) ? 0 : 1;
                hand[k].at += k ? go_ : -go_;
            }
        }
        const float over = on[0] && on[1] ? smooth((hand[0].at - hand[1].at + 35 * kDeg) / (50 * kDeg)) : 0;
        for (int k = 0; k < 2; k++) raise[k] += ((k == upper ? over : 0) - raise[k]) * (1 - std::exp(-dt / 0.07f));
    }

private:
    static constexpr float kApart = 26 * kDeg;
    void send(int k, float to, float takes, float speed, bool other) {
        Hand& h = hand[k];
        if (other) {  // (clear of where the other will be by then: short of it)
            const float there = hand[1 - k].at + speed * takes;
            if (std::fabs(to - there) < kApart) to = k ? there + kApart : there - kApart;
        }
        h.moves = true, h.from = h.at, h.to = to, h.gone = 0, h.takes = std::max(takes, 0.02f), h.set = speed;
        upper = k;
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

// The fingers of the game's own hand are closed round the rim. So the places they are at while the wheel turns are on a
// circle, and that is the rim's, whatever the car's bones say. (The wrist goes round another one: it hardly turns with the
// wheel, so its circle is off by as much as it is from the fingers.) The places, one for each 15 degrees round:
struct Rounds {
    static constexpr int kBins = 24;
    Vec at[kBins];
    bool have[kBins] = {};
    int looks = 0;
    bool told = false;  // (for the log)

    void look(const Wheel& w, Vec grip) {
        const Vec v = grip - w.middle, p{dot(v, w.right()), dot(v, w.up()), dot(v, w.axis)};
        const int b = std::clamp(int((std::atan2(p.x, p.y) + kPi) / (2 * kPi) * kBins), 0, kBins - 1);
        at[b] = have[b] ? at[b] + (p - at[b]) * 0.15f : p;
        have[b] = true, looks++;
    }
    // W is the wheel the places were looked at with. True: BETTER is the one they go round.
    bool fit(const Wheel& w, Wheel& better) const {
        // (seen along a column that is a little off a circle isn't round: so again along the better one)
        Rounds r = *this;
        better = w;
        for (int i = 0; i < 3; i++) {
            const Wheel from = better;
            if (!r.once(from, better)) return false;
            for (int b = 0; b < kBins; b++) {
                if (!have[b]) continue;
                const Vec v = from.middle + from.right() * r.at[b].x + from.up() * r.at[b].y + from.axis * r.at[b].z - better.middle;
                r.at[b] = {dot(v, better.right()), dot(v, better.up()), dot(v, better.axis)};
            }
        }
        return length(better.middle - w.middle) < 0.14f;
    }

private:
    bool once(const Wheel& w, Wheel& better) const {
        int n = 0;
        double m[3][5] = {};  // x, y, 1 against themselves, x2 + y2 and z
        for (int i = 0; i < kBins; i++) {
            if (!have[i]) continue;
            const double r[3] = {at[i].x, at[i].y, 1}, q = r[0] * r[0] + r[1] * r[1];
            for (int a = 0; a < 3; a++) {
                for (int b = 0; b < 3; b++) m[a][b] += r[a] * r[b];
                m[a][3] += r[a] * q, m[a][4] += r[a] * double(at[i].z);
            }
            n++;
        }
        if (n < 7) return false;  // (a hundred degrees of it, or the circle is a guess)
        for (int c = 0; c < 3; c++) {
            int best = c;
            for (int i = c + 1; i < 3; i++) if (std::fabs(m[i][c]) > std::fabs(m[best][c])) best = i;
            if (std::fabs(m[best][c]) < 1e-7) return false;
            for (int j = 0; j < 5; j++) std::swap(m[c][j], m[best][j]);
            for (int i = 0; i < 3; i++) {
                if (i == c) continue;
                const double k = m[i][c] / m[c][c];
                for (int j = 0; j < 5; j++) m[i][j] -= k * m[c][j];
            }
        }
        const double cx = m[0][3] / m[0][0] / 2, cy = m[1][3] / m[1][1] / 2, k = m[2][3] / m[2][2];
        const double zx = m[0][4] / m[0][0], zy = m[1][4] / m[1][1], z = m[2][4] / m[2][2];
        const double out = std::sqrt(std::max(0.0, k + cx * cx + cy * cy));
        if (!(out > 0.08 && out < 0.36 && std::hypot(cx, cy) < 0.13 && std::hypot(zx, zy) < 0.45)) return false;
        for (int i = 0; i < kBins; i++) {  // (they have to be on it, all of them)
            if (!have[i]) continue;
            if (std::fabs(std::hypot(at[i].x - cx, at[i].y - cy) - out) > 0.015) return false;
            if (std::fabs(zx * at[i].x + zy * at[i].y + z - at[i].z) > 0.012) return false;
        }
        better.axis = unit(w.axis - w.right() * float(zx) - w.up() * float(zy));
        better.middle = w.middle + w.right() * float(cx) + w.up() * float(cy) + w.axis * float(zx * cx + zy * cy);
        return better.sane();
    }
};

// How much of a turn DELTA the hand makes with the rim: all of a small one, and never more than about MOST
inline float wristTurn(float delta, float most) { return most > 1e-3f ? most * std::tanh(delta / most) : 0.f; }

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
    static void write(uint8_t* p, Place v) {
        const float f[7] = {v.q.x, v.q.y, v.q.z, v.q.w, v.t.x, v.t.y, v.t.z};
        memcpy(p, f, sizeof(f));
    }
};

constexpr int kArmBones = 320;
enum Part : uint8_t { BESIDE, UPPER, FORE, HAND };

// One arm: every bone that hangs from his collarbone, and how they all were as he held the wheel straight.
struct Arm {
    bool ok = false;     // its bones are known
    bool learnt = false; // and how it holds this wheel
    int collar = -1, upper = -1, fore = -1, hand = -1, n = 0;
    uint16_t bone[kArmBones];
    int16_t parent[kArmBones];
    uint8_t part[kArmBones];
    Place rest[kArmBones];  // from the collarbone, the wheel straight
    Place hold;             // the hand then, and the middle of its grip
    Vec palm;
    float round = 0;        // where round the rim that is

    // PARENT(b): bone b's parent or -1, for every bone of the skeleton. False when it isn't an arm.
    template <class F>
    bool find(int bones, int u, int f, int h, F&& parentOf) {
        *this = Arm();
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
        for (int b = 0; b < bones; b++) {
            if (b == c || !under(b, c)) continue;
            if (n == kArmBones) return n = 0, false;
            bone[n] = uint16_t(b), parent[n] = int16_t(parentOf(b));
            part[n] = under(b, h) ? HAND : under(b, f) ? FORE : under(b, u) ? UPPER : BESIDE;
            n++;
        }
        collar = c, upper = u, fore = f, hand = h;
        return ok = true;
    }

    // The fingers are round the rim: their middle is where it runs through the hand. Nothing seen of them: the wrist
    Vec grip(const Bones& s) const {
        Vec sum;
        int fingers = 0;
        for (int i = 0; i < n; i++)
            if (part[i] == HAND && bone[i] != hand && parent[i] != hand) sum = sum + Bones::read(s.object(bone[i])).t, fingers++;
        return fingers ? sum * (1.f / float(fingers)) : Bones::read(s.object(hand)).t;
    }

    // The arm as it is now is how he holds the wheel straight ahead: kept, K of it (1: all at once).
    void learn(const Bones& s, const Wheel& w, float k) {
        const Place back = inverse(Bones::read(s.object(collar)));
        if (!learnt) k = 1;
        for (int i = 0; i < n; i++) {
            const Place rel = back * Bones::read(s.object(bone[i]));
            rest[i] = k >= 1 ? rel : mix(rest[i], rel, k);
        }
        const Place h = Bones::read(s.object(hand));
        const Vec in = grip(s);
        hold = learnt ? mix(hold, h, k) : h, palm = learnt ? mix(palm, in, k) : in;
        round = w.round(palm);
        learnt = finite(hold.t) && finite(palm);
    }

    // The other arm's hold, as in a mirror. Right and left are each other's image, but for the axes of their bones, which
    // may point the other way: which do is read from where the bones are on their parents. OF is the other arm, learnt,
    // and its bones come in the same order. False: these two aren't a pair, and nothing is changed.
    bool mirror(const Bones& s, const Wheel& w, const Arm& of) {
        if (!ok || !of.ok || !of.learnt) return false;
        const int by = hand - of.hand;
        if (upper - of.upper != by || fore - of.fore != by) return false;
        static int16_t twin[kArmBones];  // (one thread, as in pose)
        static const Vec kFlip[4] = {{-1, 1, 1}, {1, -1, 1}, {1, 1, -1}, {-1, -1, -1}};
        float off[4] = {0, 0, 0, 0};
        int pairs = 0;
        for (int i = 0, j = 0; i < n; i++) {
            twin[i] = -1;
            const int b = bone[i] - by;
            while (j < of.n && of.bone[j] < b) j++;
            if (j >= of.n || of.bone[j] != b || of.part[j] != part[i] || part[i] == BESIDE) continue;
            if (bone[i] != upper && of.parent[j] != parent[i] - by) continue;
            const Vec me = Bones::read(s.local(bone[i])).t, it = Bones::read(s.local(b)).t;
            if (bone[i] != upper) {
                if (std::fabs(length(me) - length(it)) > 0.004f) continue;
                for (int f = 0; f < 4; f++) off[f] += length(me - Vec{it.x * kFlip[f].x, it.y * kFlip[f].y, it.z * kFlip[f].z});
                pairs++;
            }
            twin[i] = int16_t(j);
        }
        int f = 0;
        for (int i = 1; i < 4; i++) if (off[i] < off[f]) f = i;
        if (pairs < 6 || off[f] > 0.004f * float(pairs)) return false;
        const Vec flip = kFlip[f];
        const auto image = [&](Place p) {  // in a pair's own axes
            return Place{{-p.q.x * flip.x, -p.q.y * flip.y, -p.q.z * flip.z, p.q.w}, {p.t.x * flip.x, p.t.y * flip.y, p.t.z * flip.z}};
        };
        static Place had[kArmBones];
        const Place back = inverse(Bones::read(s.object(collar)));
        int at[3] = {-1, -1, -1};
        for (int i = 0; i < n; i++) {
            had[i] = learnt ? rest[i] : back * Bones::read(s.object(bone[i]));
            if (bone[i] == upper) at[0] = i;
            if (bone[i] == fore) at[1] = i;
            if (bone[i] == hand) at[2] = i;
        }
        for (int i : at) if (i < 0 || twin[i] < 0) return false;
        for (int i = 0; i < n; i++) {
            if (twin[i] >= 0) { rest[i] = image(of.rest[twin[i]]); continue; }
            rest[i] = had[i];
            for (int j = 0; j < i; j++)  // (a sleeve's bone goes with the one it hangs from)
                if (bone[j] == parent[i]) { rest[i] = rest[j] * (inverse(had[j]) * had[i]); break; }
        }
        const float mid = 2 * w.middle.x;
        const auto across = [&](Vec v) { return Vec{mid - v.x, v.y, v.z}; };
        // The image of the turn: seen in the mirror, and then the axes that point the other way
        const Quat seen{of.hold.q.x, -of.hold.q.y, -of.hold.q.z, of.hold.q.w};
        const Quat axes = f == 0 ? Quat{} : f == 1 ? Quat{0, 0, 1, 0} : f == 2 ? Quat{0, 1, 0, 0} : Quat{1, 0, 0, 0};
        hold = {seen * axes, across(of.hold.t)}, palm = across(of.palm), round = w.round(palm);
        return learnt = finite(hold.t) && finite(palm);
    }

    // Where the hand is, holding the rim at AT round it, LIFTED metres off it, ACROSS of the way to its middle
    Place goal(const Wheel& w, float at, float lifted, float wrist, float across = 0) const {
        float by = at - round;
        const Vec grip = w.middle + turn(w.spun(by), palm - w.middle) * (1 - across) + w.axis * lifted;
        const Quat q = w.spun(wristTurn(by, wrist));
        return {q * hold.q, grip + turn(q, hold.t - palm)};
    }

    // Puts the hand at GOAL, SHARE of the way from where the game has the arm (1: all), the elbow up by RAISED (radians).
    // False: not done.
    bool pose(const Bones& s, Place goal, float share, float raised = 0) const {
        if (!ok || !learnt || share <= 0 || !finite(goal.t)) return false;
        const Place c = Bones::read(s.object(collar));
        static Place now[kArmBones];  // (one thread at a time comes here: the caller sees to it)
        int iu = -1, jf = -1, ih = -1;
        for (int i = 0; i < n; i++) {
            now[i] = c * rest[i];
            if (bone[i] == upper) iu = i;
            if (bone[i] == fore) jf = i;
            if (bone[i] == hand) ih = i;
        }
        if (iu < 0 || jf < 0 || ih < 0) return false;
        const Vec sh = now[iu].t, el = now[jf].t, wr = now[ih].t;
        const float l1 = length(el - sh), l2 = length(wr - el);
        if (!(l1 > 0.05f && l1 < 1 && l2 > 0.05f && l2 < 1)) return false;
        const Vec to = goal.t - sh, dir = unit(to, {0, 1, 0});
        const float reach = std::clamp(length(to), std::fabs(l1 - l2) + 0.01f, (l1 + l2) * 0.998f);
        // The elbow on the side it was on
        const Vec was = el - sh;
        Vec pole = unit(was - dir * dot(was, dir), unit(Vec{0, 0, -1} - dir * -dir.z));
        if (raised > 0) {  // (out and up, whichever arm it is)
            const Vec up = unit(Vec{0, 0, 1} - dir * dir.z, pole), outward = unit(Vec{sh.x < 0 ? -1.f : 1.f, 0, 0}, pole);
            const float away = dot(cross(dir, pole), outward * 0.5f + up) < 0 ? -raised : raised;
            pole = turn(about(dir, away), pole);
        }
        const float cosA = std::clamp((l1 * l1 + reach * reach - l2 * l2) / (2 * l1 * reach), -1.f, 1.f);
        const Vec elbow = sh + dir * (l1 * cosA) + pole * (l1 * std::sqrt(1 - cosA * cosA));
        const Vec wrist = sh + dir * reach;
        const Quat qu = arc(unit(el - sh), unit(elbow - sh));
        const Vec wr1 = sh + turn(qu, wr - sh);
        const Quat qf = arc(unit(wr1 - elbow), unit(wrist - elbow));
        // The hand's own turn, and the part of it that is the forearm's twist
        const Quat qh = goal.q * conj(qf * qu * now[ih].q);
        const Vec along = unit(wrist - elbow);
        float twist = 2 * std::atan2(dot({qh.x, qh.y, qh.z}, along), qh.w);
        if (twist > kPi) twist -= 2 * kPi;
        if (twist < -kPi) twist += 2 * kPi;
        const Vec line = unit(was);
        for (int i = 0; i < n; i++) {
            Place p = now[i];
            if (part[i] == BESIDE) {  // the shoulder's helpers: by how far along the arm they are
                const float k = std::clamp(0.5f + 2 * dot(p.t - sh, line) / l1, 0.f, 1.f);
                const Quat q = mix(Quat{}, qu, k);
                p = {q * p.q, sh + turn(q, p.t - sh)};
            } else {
                p = {qu * p.q, sh + turn(qu, p.t - sh)};
                if (part[i] >= FORE) p = {qf * p.q, elbow + turn(qf, p.t - elbow)};
                if (part[i] == FORE && bone[i] != fore) {
                    const float k = 0.85f * std::clamp(dot(p.t - elbow, along) / l2, 0.f, 1.f);
                    const Quat q = about(along, twist * k);
                    p = {q * p.q, elbow + turn(q, p.t - elbow)};
                } else if (part[i] == HAND) {
                    p = {qh * p.q, wrist + turn(qh, p.t - wrist)};
                }
            }
            p.q = unit(p.q);
            now[i] = p;
            if (!finite(p.t) || !std::isfinite(p.q.w + p.q.x + p.q.y + p.q.z)) return false;
        }
        for (int i = 0; i < n; i++)
            Bones::write(s.object(bone[i]), share >= 1 ? now[i] : mix(Bones::read(s.object(bone[i])), now[i], share));
        for (int i = 0; i < n; i++) {
            const Place up = Bones::read(s.object(parent[i])), p = Bones::read(s.object(bone[i]));
            Bones::write(s.local(bone[i]), inverse(up) * p);
        }
        return true;
    }
};

}  // namespace steerfx
