// roomfx.h: a camera that keeps out of the world. No Windows and no game in it, so the test runs it as it is.
//
// His word, Dec 30, 9:08 PM: "just implement something so the camera doesn't clip with the objects around the world.
// Let's fix that. Spend some time on it." Until then the drift camera was put where its rule said, wall or no wall
// (the bike's, the boat's and the drag wheelie's are the same camera), the air camera went 20% further out than the
// game's own had room for, and the foot camera looked once from the head to its place.
//
// A camera's place is the end of an arm: from a ROOT that is surely in the open (inside the player's own vehicle, his
// head), up a MAST to a TOP over the roof, and from there along the ARM to the PLACE wanted. Two threads work on it:
//
//   the script's (Scout): the only one that may ask the game for a ray. On each of its ticks it looks along the mast
//   and the arm for what is in the way, and beside, over and under the camera for what is close, and says how much of
//   each is free (Room).
//   the camera's (Fit): on every frame drawn it brings the camera in by what the scout said: quickly in, slowly and
//   gently out again, so that a wall that comes and goes between two ticks doesn't pump the picture.
//
// What is in the way:
//   the map (a wall, the ground, a roof): at once. So is a thing standing on it (a container, a dumpster).
//   a post (a lamp, a sign, a trunk: anything that ends within THIN to both sides): never. The camera goes on past
//     it, as every chase camera does; coming in for each lamp post of a street would be a jump at every one.
//   another vehicle: once it has been there for a moment (a bus behind him; not a car that crosses the arm).
//   people: never (his own driver and passengers are people too, and the ray starts among them).
// With the arm cut short the camera slides in along it, at its own height: it ends over the roof, never inside the
// car, and a ceiling over the car brings the whole arm down under it.
// With nothing in the way the answer is 1, 1 and no push, and the camera's place is the rule's own to the last bit.
#pragma once

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <limits>

namespace roomfx {

struct Vec {
    float x = 0, y = 0, z = 0;
    Vec operator+(Vec o) const { return {x + o.x, y + o.y, z + o.z}; }
    Vec operator-(Vec o) const { return {x - o.x, y - o.y, z - o.z}; }
    Vec operator*(float s) const { return {x * s, y * s, z * s}; }
};
inline float dot(Vec a, Vec b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
inline float length(Vec a) { return std::sqrt(dot(a, a)); }
inline bool finite(Vec a) { return std::isfinite(a.x) && std::isfinite(a.y) && std::isfinite(a.z); }
inline float share(float dt, float t) { return t > 1e-4f ? 1 - std::exp(-dt / t) : 1.f; }

// ---- what the script's thread is given, and what it says ----------------------------------------------------------

enum Kind : int { NOTHING = 0, MAP, VEHICLE, OBJECT, PED, FAILED };
struct Hit {  // what a ray met first
    Kind kind = NOTHING;
    float at = 0;      // metres from where the ray began
    uint64_t who = 0;  // which vehicle (anything that stays the same for the same one)
};

struct Rig {  // the arm as the rule wants it, from the vehicle's (or the player's) place, in the world's axes
    Vec root, top, place;
    Vec right;                // the camera's right hand, level: across the arm
    float mast = 1, arm = 1;  // where the camera's thread has brought it by now (the scout looks beside it there)
    uint32_t count = 0;       // another with every frame it was said on
};

struct Room {  // the scout's answer
    float mast = 1, arm = 1;  // the share of each that is free, 0 to 1
    Vec push;                 // metres to move the camera by, away from what is close beside, over and under it
    uint32_t count = 0;       // another with every look
};

struct Sizes {  // for one kind of camera
    float skin = 0.35f;   // metres the camera stays off what is in the arm's way
    float clear = 0.45f;  // and off what is beside it, over it and under it (0: not looked for)
    float thin = 0.6f;    // what ends within this to both sides is a post (0: nothing is)
};

struct Tally {  // for the log
    uint32_t looks = 0, rays = 0, failed = 0;
    uint32_t map = 0, vehicles = 0, objects = 0, people = 0, posts = 0;  // looks on which the arm met one
    void clear() { *this = Tally(); }
};

class Scout {
public:
    void reset() { *this = Scout(); }
    const Tally& tally() const { return tally_; }
    void counted() { tally_.clear(); }
    const Room& room() const { return room_; }

    // Is a look due? On every tick while anything moves. While he stands and the camera is where it was: on every
    // fourth, and no later than kIdleMs after the last one (the camera's thread takes a scout that says nothing for
    // kStale seconds for gone, however slowly the ticks come). MS: the clock that look() is given.
    bool due(const Rig& g, Vec at, uint32_t ms) {
        const bool still = begun_ && length(at - at_) < kStill && length(g.top - rig_.top) < kStill &&
                           length(g.place - rig_.place) < kStill && std::fabs(g.arm - rig_.arm) < 0.003f &&
                           std::fabs(g.mast - rig_.mast) < 0.003f;
        if (still && ++idle_ < kIdle && ms - looked_ < kIdleMs) return false;
        idle_ = 0;
        return true;
    }

    // One look. AT: the vehicle's place in the world now. MS: any clock in milliseconds. RAY: Hit ray(Vec from, Vec to),
    // the game's own, through everything of the player's own vehicle.
    template <class Ray>
    const Room& look(const Rig& g, Vec at, uint32_t ms, const Sizes& s, Ray&& ray) {
        tally_.looks++, turn_++;
        begun_ = true, at_ = at, rig_ = g, looked_ = ms;
        if (!finite(at) || !finite(g.root) || !finite(g.top) || !finite(g.place)) return room_;
        const Vec mastV = g.top - g.root, armV = g.place - g.top;
        const float mastL = length(mastV), armL = length(armV);

        // the mast: is there a ceiling between the car and where the arm begins? Looked for now and then, and on every
        // look while there is one
        if (mastL > 0.05f) {
            if (room_.mast < 1 || turn_ % kMastEvery == 1) {
                const float len = mastL + s.skin;
                const float way = freeWay(ray, at + g.root, mastV * (1 / mastL), len, nullptr, 0, ms, false);
                if (way >= 0) room_.mast = way >= len ? 1.f : std::clamp((way - s.skin) / mastL, 0.f, 1.f);
            }
        } else {
            room_.mast = 1;
        }
        const Vec top = at + g.root + mastV * room_.mast;

        // the arm
        if (armL > 0.05f) {
            const Vec dir = armV * (1 / armL);
            const Vec* side = s.thin > 0 && length(g.right) > 0.5f ? &g.right : nullptr;
            const float len = armL + s.skin;
            const float way = freeWay(ray, top, dir, len, side, s.thin, ms, true);
            if (way >= 0) room_.arm = way >= len ? 1.f : std::clamp((way - s.skin) / armL, 0.f, 1.f);
        } else {
            room_.arm = 1;
        }

        // beside the camera, over it and under it: one side on each look, and one more that has something close
        if (s.clear > 0 && length(g.right) > 0.5f) {
            const Vec here = at + g.root + mastV * std::min(g.mast, room_.mast) + armV * std::min(g.arm, room_.arm);
            const Vec ways[4] = {g.right, g.right * -1.f, Vec{0, 0, 1}, Vec{0, 0, -1}};
            const int first = int(turn_ % 4);
            feel(ray, here, ways[first], first, s.clear);
            for (int n = 1; n < 4; n++) {
                const int i = (int(close_) + n) % 4;
                if (i == first || !(need_[i] > 0)) continue;
                feel(ray, here, ways[i], i, s.clear), close_ = uint8_t(i);
                break;
            }
            room_.push = ways[0] * (need_[1] - need_[0]) + ways[2] * (need_[3] - need_[2]);
        } else {
            room_.push = {};
            for (float& n : need_) n = 0;
        }
        room_.count++;
        return room_;
    }

private:
    static constexpr float kStill = 0.03f;       // metres: less than this from one tick to the next is standing
    static constexpr int kIdle = 4;              // while he stands, every so many ticks
    static constexpr uint32_t kIdleMs = 150;     // and no later than this after the last look
    static constexpr uint32_t kMastEvery = 6;    // looks
    static constexpr int kCasts = 4;             // rays along one way at the most: the first, and three looks past
    static constexpr float kPast = 0.5f;         // metres past a person or a post the next ray begins
    static constexpr float kPostDeep = 0.6f;     // metres behind a post the rays beside it still look
    static constexpr float kSame = 1.f;          // metres: a wall or a post this near the last one is the same one
    static constexpr uint32_t kSameMs = 400;     // for this long
    static constexpr uint32_t kVehicleMs = 120;  // another vehicle counts once it has been in the way for this long
    static constexpr uint32_t kVehicleGap = 250; // and is the same one while it isn't away for longer than this

    template <class Ray> Hit shoot(Ray& ray, Vec from, Vec to) {
        tally_.rays++;
        Hit h = ray(from, to);
        if (h.kind == FAILED) tally_.failed++;
        else if (h.kind != NOTHING && !(h.at >= 0)) h.at = 0;  // (and a NaN)
        return h;
    }

    // How far FROM along DIR is free, LEN at the most. Under 0: nothing new was learned on this look.
    // SIDE: across the way, for telling a post from a wall (none: everything is a wall).
    template <class Ray>
    float freeWay(Ray& ray, Vec from, Vec dir, float len, const Vec* side, float thin, uint32_t ms, bool count) {
        float done = 0;
        bool met[5] = {};
        const auto tell = [&] {
            if (!count) return;
            tally_.map += met[MAP], tally_.vehicles += met[VEHICLE], tally_.objects += met[OBJECT];
            tally_.people += met[PED];
        };
        for (int n = 0; n < kCasts; n++) {
            const Hit h = shoot(ray, from + dir * done, from + dir * len);
            if (h.kind == FAILED) return tell(), -1.f;
            if (h.kind == NOTHING) return tell(), len;
            const float to = done + h.at;
            met[h.kind] = true;
            if (h.kind == PED) {
                done = to + kPast;
            } else if (h.kind == VEHICLE) {
                if (h.who != car_ || ms - carSeen_ > kVehicleGap) car_ = h.who, carSince_ = ms;
                carSeen_ = ms;
                return tell(), ms - carSince_ >= kVehicleMs ? to : -1.f;
            } else {
                const bool wall = std::fabs(to - wallTo_) < kSame && ms - wallMs_ < kSameMs;
                bool post = !wall && side && std::fabs(to - postTo_) < kSame && ms - postMs_ < kSameMs;
                if (!wall && !post && side) post = isPost(ray, from, dir, to, *side, thin);
                if (!post) return wallTo_ = to, wallMs_ = ms, tell(), to;
                postTo_ = to, postMs_ = ms;
                if (count) tally_.posts++;
                done = to + kPast;
            }
            if (done >= len) return tell(), len;
        }
        return tell(), done;  // (too much in the way to look past: no further than the last of it)
    }

    // Does what the way met at TO end within THIN to both sides? Two rays beside the way, as far as a little behind it.
    template <class Ray> bool isPost(Ray& ray, Vec from, Vec dir, float to, Vec side, float thin) {
        for (const float hand : {1.f, -1.f}) {
            const Vec a = from + side * (thin * hand);
            const Hit h = shoot(ray, a, a + dir * (to + kPostDeep));
            if (h.kind != NOTHING && h.kind != PED) return false;  // (and a ray that couldn't run: a wall, to be safe)
        }
        return true;
    }

    template <class Ray> void feel(Ray& ray, Vec here, Vec way, int i, float clear) {
        const Hit h = shoot(ray, here, here + way * clear);
        if (h.kind == FAILED) return;
        need_[i] = h.kind == NOTHING || h.kind == PED ? 0.f : std::clamp(clear - h.at, 0.f, clear);
    }

    Room room_;
    Rig rig_;
    Vec at_;
    Tally tally_;
    float need_[4] = {};  // metres too close: to the right, to the left, over it, under it
    float wallTo_ = -100, postTo_ = -100;
    uint32_t wallMs_ = 0, postMs_ = 0, carSince_ = 0, carSeen_ = 0, turn_ = 0, looked_ = 0;
    uint64_t car_ = 0;
    int idle_ = 0;
    uint8_t close_ = 0;
    bool begun_ = false;
};

// ---- the camera's thread ------------------------------------------------------------------------------------------

constexpr float kIn = 0.06f;    // seconds: in, as a wall comes into the way (most of it within three frames)
constexpr float kOut = 0.9f;    // seconds: out again, off gently and in gently
constexpr float kHold = 0.25f;  // seconds it waits before it goes out again
constexpr float kPushIn = 0.1f, kPushOut = 0.35f;
constexpr float kStale = 0.6f;  // seconds without a look: the scout is gone, and the camera goes out again

struct Pace {  // seconds: in, out again, and the wait between (as above, unless the mod says others: Tune)
    float in = kIn, out = kOut, hold = kHold;
};

class Ease {  // a share on its way to what is free
public:
    void set(float to) { at_ = to, goes_ = 0, held_ = 0; }
    float at() const { return at_; }
    float step(float want, float dt, const Pace& p = Pace()) {
        if (!(dt > 0)) return at_;
        if (want < at_) {
            at_ += (want - at_) * share(dt, p.in), goes_ = 0, held_ = p.hold;
        } else if (held_ > 0) {
            held_ -= dt;
        } else if (want > at_) {
            // a spring just stiff enough not to swing past: there in about p.out seconds
            const float k = 4.744f / std::max(p.out, 0.05f), e = std::exp(-k * dt), d = at_ - want, c = goes_ + k * d;
            at_ = want + (d + c * dt) * e, goes_ = (goes_ - c * k * dt) * e;
            if (want - at_ < 1e-4f) at_ = want, goes_ = 0;
        }
        return at_;
    }

private:
    float at_ = 1, goes_ = 0, held_ = 0;
};

class Fit {
public:
    // Nothing is in the way, as far as is known. SEEN: the count of the scout's latest so far. That one was found for
    // another drive, at another place, so it isn't gone by: the camera waits for the next.
    void reset(uint32_t seen = 0) { *this = Fit(), count_ = seen; }
    float mast() const { return mast_.at(); }
    float arm() const { return arm_.at(); }
    Vec push() const { return push_; }
    // Is the camera where the rule has it, to the last bit?
    bool whole() const { return mast_.at() >= 1 && arm_.at() >= 1 && push_.x == 0 && push_.y == 0 && push_.z == 0; }

    // One frame: R is the scout's latest, DT the frame's seconds. ON: false lets the camera out again (the switch is
    // off, another view shows).
    void step(const Room& r, float dt, bool on, const Pace& p = Pace()) {
        if (!(dt > 0)) return;
        if (r.count != count_) count_ = r.count, quiet_ = 0;
        else quiet_ = std::min(quiet_ + dt, 10.f);
        const bool heard = on && quiet_ < kStale;
        mast_.step(heard ? std::clamp(r.mast, 0.f, 1.f) : 1.f, dt, p);
        arm_.step(heard ? std::clamp(r.arm, 0.f, 1.f) : 1.f, dt, p);
        const Vec want = heard && finite(r.push) ? r.push : Vec{};
        const Vec d = want - push_;
        push_ = push_ + d * share(dt, dot(want, want) > dot(push_, push_) ? kPushIn : kPushOut);
        if (dot(want, want) == 0 && dot(push_, push_) < 1e-6f) push_ = {};
    }

    // The camera's place from the vehicle's, with what is free: G's own place while everything is.
    Vec place(const Rig& g) const {
        if (whole()) return g.place;
        return g.root + (g.top - g.root) * mast_.at() + (g.place - g.top) * arm_.at() + push_;
    }

private:
    Ease mast_, arm_;
    Vec push_;
    uint32_t count_ = 0;
    float quiet_ = 10;
};

// ---- tuning while the game runs -----------------------------------------------------------------------------------
// The numbers above are guesses until the camera has been seen at walls in the game, and a plugin's own numbers can
// only be changed by starting the game again. So the mod may say others (its config.lua, which it reads again when
// the file is saved), and the plugin goes by those from then on.

struct Said {  // what the mod said. A number that is none: nothing was said, and it is as built
    float skin = std::numeric_limits<float>::quiet_NaN(), clear = skin, thin = skin;  // (Sizes)
    float in = skin, out = skin, hold = skin;                                         // (Pace)
    // Which of the game's kinds of thing a ray meets, as the game's own number for it (0: all of them). Which bit is
    // what hasn't been measured in this game; in the ones before it, 256 was the plants.
    double kinds = 0;
};

class Tune {  // said on one thread, read on others: each number by itself
public:
    explicit Tune(const Sizes& built) : built_(built) { set(Said()); }
    // Each number is held to what makes sense. True: something is other than it was.
    bool set(const Said& s) {
        const Sizes had = sizes();
        const Pace went = pace();
        const int met = kinds();
        skin_ = pick(s.skin, built_.skin, 0.05f, 2.f), clear_ = pick(s.clear, built_.clear, 0.f, 2.f);
        thin_ = pick(s.thin, built_.thin, 0.f, 3.f);
        in_ = pick(s.in, kIn, 0.005f, 0.5f), out_ = pick(s.out, kOut, 0.1f, 5.f), hold_ = pick(s.hold, kHold, 0.f, 3.f);
        kinds_ = s.kinds >= 1 && s.kinds < 4294967296.0 ? static_cast<int>(static_cast<uint32_t>(s.kinds)) : -1;
        const Sizes now = sizes();
        const Pace goes = pace();
        return had.skin != now.skin || had.clear != now.clear || had.thin != now.thin || went.in != goes.in ||
               went.out != goes.out || went.hold != goes.hold || met != kinds();
    }
    Sizes sizes() const { return {skin_.load(), clear_.load(), thin_.load()}; }
    Pace pace() const { return {in_.load(), out_.load(), hold_.load()}; }
    int kinds() const { return kinds_.load(); }  // (-1: all)
    // Everything as built?
    bool plain() const {
        const Sizes s = sizes();
        const Pace p = pace();
        return s.skin == built_.skin && s.clear == built_.clear && s.thin == built_.thin && p.in == kIn &&
               p.out == kOut && p.hold == kHold && kinds() == -1;
    }

private:
    static float pick(float said, float usual, float low, float high) {
        return std::isfinite(said) ? std::clamp(said, low, high) : usual;
    }
    const Sizes built_;
    std::atomic<float> skin_{0}, clear_{0}, thin_{0}, in_{kIn}, out_{kOut}, hold_{kHold};
    std::atomic<int> kinds_{-1};
};

}  // namespace roomfx
