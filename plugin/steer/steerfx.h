// The steering wheel's rule, and the two hands on it: plain sums, nothing of the game or of Windows (MIT licence).
// ViceSteer.cpp gives it the game's wheel and the driver's bones; steer/test/rule_test.cpp runs it without a game.
// The same file is in ViceSteering and in ViceUnleashed: change both.
//
// Rim       the angle the wheel is turned to. The game turns it 135 degrees each way in a car; a real one goes 450. So
//           the game's own angle is stretched, and the wheel spins no faster than arms could spin it.
// Hands     who holds the rim where. A hand that holds it goes round with it. One that gets to the end of its reach lets
//           go, goes back over the rim and takes it again further round, the other holding meanwhile. Too fast for that:
//           the rim runs through the hands.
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

struct Tune {
    float lock = 450 * kDeg;    // the wheel, each way: half of 900
    float rate = 900 * kDeg;    // it turns no faster than this, a second
    float soft = 0.05f;         // and follows the game's in about this long, s
    float over = 110 * kDeg;    // a hand goes this far from where it rests: over the top,
    float under = 60 * kDeg;    // and down the rim
    float takeOver = 75 * kDeg;   // letting go it takes the rim again here: reaching over the top,
    float takeUnder = 35 * kDeg;  // or under where it rests
    float move = 0.28f;         // how long that takes at the most, s
    float quick = 0.13f;        // and at the least, with the wheel spinning
    float lift = 0.05f;         // the hand comes off the rim by this much on the way, m
    float wrist = 70 * kDeg;    // a hand turns with the rim up to about here, and then the rim turns in it
    float settle = 0.45f;       // the wheel still for this long: a hand far from its place goes back to it, s
};

// ---- the wheel ------------------------------------------------------------------------------------------------------

struct Rim {
    float most = 135 * kDeg;  // the furthest the game turns this car's own wheel
    float at = 0, speed = 0;
    bool fresh = true;

    void reset() { *this = Rim(); }
    // GAME: the angle the game would give the wheel now. Returns what it gets instead. ON false: back to the game's own
    // at the same pace (rests() once it is there).
    float step(float game, float dt, const Tune& t, bool on = true) {
        if (!std::isfinite(game)) return at;
        // (135 in cars; a model that says nothing of it has 360)
        if (std::fabs(game) > most * 1.04f) most = std::max(360 * kDeg, std::fabs(game));
        const float want = on ? std::clamp(game / most, -1.f, 1.f) * t.lock : game;
        if (fresh) fresh = false, at = game, speed = 0;  // (it sets off from where the game has it)
        dt = std::clamp(dt, 0.f, 0.1f);
        if (dt <= 0) return at;
        const float go = (want - at) * (t.soft > 0 ? 1 - std::exp(-dt / t.soft) : 1.f);
        const float now = std::clamp(go, -t.rate * dt, t.rate * dt);
        at += now, speed = now / dt;
        return at;
    }
    bool rests(float game) const { return fresh || std::fabs(at - game) < 0.02f; }
};

// ---- the hands ------------------------------------------------------------------------------------------------------

// Hand 0 is the left one, 1 the right one. INWARD is how far a hand is from its resting place towards the top and over.
struct Hand {
    float home = 0;         // where it rests, round from the top
    float at = 0;           // where it is
    bool moves = false;     // off the rim, on its way to TO
    float from = 0, to = 0, gone = 0, takes = 0;
    float way() const { return moves ? std::clamp(gone / takes, 0.f, 1.f) : 0.f; }
    float lifted() const { return moves ? std::sin(kPi * way()) : 0.f; }  // 0 on the rim .. 1 furthest off it
};

struct Hands {
    Hand hand[2];
    float rim = 0, still = 0;
    bool fresh = true;
    uint32_t taken = 0, slipped = 0;  // for the log: times one took the rim again; frames the rim ran through one

    static float side(int k) { return k == 0 ? 1.f : -1.f; }
    float inward(int k, float at) const { return (at - hand[k].home) * side(k); }
    float outAt(int k, float in) const { return hand[k].home + in * side(k); }

    void rest(float left, float right) {
        for (int k = 0; k < 2; k++) {
            const float was = hand[k].home;
            hand[k].home = k ? right : left;
            if (fresh) hand[k].at = hand[k].home, hand[k].moves = false;
            else if (!hand[k].moves) hand[k].at += hand[k].home - was;
        }
    }
    void reset() { *this = Hands(); }

    // ON: which hands hold the wheel (the other is at the gears, at the window, on the phone)
    void step(float now, float dt, const Tune& t, const bool on[2]) {
        dt = std::clamp(dt, 0.f, 0.1f);
        if (fresh) fresh = false, rim = now;
        const float by = now - rim, speed = dt > 0 ? by / dt : 0;
        rim = now;
        still = std::fabs(speed) < 15 * kDeg ? still + dt : 0;
        for (int k = 0; k < 2; k++) {
            Hand& h = hand[k];
            if (!on[k]) {  // (it comes back to where it rests)
                h.moves = false, h.at = h.home;
                continue;
            }
            if (!h.moves) {
                h.at += by;
                continue;
            }
            h.gone += dt;
            const float w = smooth(h.way());
            h.at = h.from + (h.to - h.from) * w;
            if (h.gone >= h.takes) h.moves = false, h.at = h.to, taken++;
        }
        // One hand at a time, the one that is furthest past its reach first
        const bool alone = on[0] != on[1];
        const float more = alone ? 40 * kDeg : 0;
        int go = -1;
        float worst = 0;
        for (int k = 0; k < 2; k++) {
            if (!on[k] || hand[k].moves || (on[1 - k] && hand[1 - k].moves)) continue;
            const float in = inward(k, hand[k].at), past = std::max(in - t.over - more, -in - t.under - more);
            if (past > 0 && (go < 0 || past > worst)) go = k, worst = past;
        }
        if (go >= 0) {
            const float in = inward(go, hand[go].at);
            const float takes = std::clamp(std::fabs(speed) > 1e-3f ? 80 * kDeg / std::fabs(speed) : t.move, t.quick, t.move);
            send(go, outAt(go, in > 0 ? -t.takeUnder : t.takeOver), takes, speed, on[1 - go]);
        } else if (still > t.settle) {
            for (int k = 0; k < 2; k++) {
                if (!on[k] || hand[k].moves || (on[1 - k] && hand[1 - k].moves)) continue;
                if (std::fabs(inward(k, hand[k].at)) < 40 * kDeg) continue;
                send(k, hand[k].home, t.move * 1.5f, 0, on[1 - k]);
                break;
            }
        }
        // What an arm can't reach: the rim runs through that hand
        for (int k = 0; k < 2; k++) {
            if (!on[k] || hand[k].moves) continue;
            const float in = inward(k, hand[k].at), held = std::clamp(in, -t.under - more - 20 * kDeg, t.over + more + 20 * kDeg);
            if (held != in) hand[k].at = outAt(k, held), slipped++;
        }
        // and the two never on top of each other, nor crossed: the one on its way, or the one further over, gives way
        if (on[0] && on[1]) {
            const float gap = kApart - (hand[1].at - hand[0].at);
            if (gap > 0) {
                const int k = hand[0].moves != hand[1].moves ? (hand[1].moves ? 1 : 0)
                                                             : (inward(0, hand[0].at) > inward(1, hand[1].at) ? 0 : 1);
                hand[k].at += k ? gap : -gap;
            }
        }
    }

private:
    static constexpr float kApart = 32 * kDeg;
    void send(int k, float to, float takes, float speed, bool other) {
        Hand& h = hand[k];
        if (other) {  // (clear of where the other will be by then)
            const float there = hand[1 - k].at + speed * takes;
            to = k ? std::max(to, there + kApart) : std::min(to, there - kApart);
        }
        h.moves = true, h.from = h.at, h.to = to, h.gone = 0, h.takes = std::max(takes, 0.02f);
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
        return o > 0.08f - loose && o < 0.36f + loose && b > -0.10f - loose && b < 0.24f + loose;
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

    // The arm as it is now is how he holds the wheel straight ahead: kept, K of it (1: all at once).
    void learn(const Bones& s, const Wheel& w, float k) {
        const Place back = inverse(Bones::read(s.object(collar)));
        if (!learnt) k = 1;
        Vec sum;
        int fingers = 0;
        for (int i = 0; i < n; i++) {
            const Place now = Bones::read(s.object(bone[i])), rel = back * now;
            rest[i] = k >= 1 ? rel : mix(rest[i], rel, k);
            if (part[i] == HAND && bone[i] != hand && parent[i] != hand) sum = sum + now.t, fingers++;
        }
        const Place h = Bones::read(s.object(hand));
        // (the fingers are round the rim: their middle is where it runs through the hand. Nothing seen of them: the wrist)
        const Vec grip = fingers ? sum * (1.f / float(fingers)) : h.t;
        hold = learnt ? mix(hold, h, k) : h, palm = learnt ? mix(palm, grip, k) : grip;
        round = w.round(palm);
        learnt = finite(hold.t) && finite(palm);
    }

    // Where the hand is, holding the rim at AT round it, LIFTED metres off it
    Place goal(const Wheel& w, float at, float lifted, float wrist) const {
        float by = at - round;
        const Vec grip = w.middle + turn(w.spun(by), palm - w.middle) + w.axis * lifted;
        const Quat q = w.spun(wristTurn(by, wrist));
        return {q * hold.q, grip + turn(q, hold.t - palm)};
    }

    // Puts the hand at GOAL, SHARE of the way from where the game has the arm (1: all). False: not done.
    bool pose(const Bones& s, Place goal, float share) const {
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
        const Vec pole = unit(was - dir * dot(was, dir), unit(Vec{0, 0, -1} - dir * -dir.z));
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
