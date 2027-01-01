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
// The scout's answer is old by the time it shows: a tick and a frame go by, and the camera needs a moment to come in.
// At speed that is a long way. Measured on the test's street before this was in: backing up at 18 km/h the camera
// was a hand's width off the wall for half a second, and a drift's swing at 6 m/s took it through one. So the scout
// also looks at where the camera will be LEAD seconds on, going by how it goes through the world now:
//   along the arm: as much further as the end backs up by then (he reverses, or slides the way his camera is), and
//   what is met is that much nearer.
//   across it (a drift's swing at a wall; on foot the camera turned round him, or a step sideways past a corner): a
//   second way, from the top to where the end will be by then, at the height it is now. What is in that way is in
//   the arm's by then, and the camera comes in for it now. Where that is: the vehicle goes on along its way as that
//   bends, and the arm turns on round it as it does now. (In a straight line from where the end is, it would be a
//   hand's width outside its own way in every bend, and that way would meet what the camera only goes past.)
//   over it and under it: the ray goes up or down from where the camera will be by then, as much further as it
//   rises or falls by then. So it finds the ground the camera comes down on (a ledge he drove off, the lip of a
//   ramp) before the camera is there, and on a hill, where the ground falls as fast as the camera, nothing more
//   than it would standing.
// It is the speed through the world that counts, not the swing against the car: in a bend the tail swings out
// against the car all the way round, and comes no nearer to the rail outside. And nothing BESIDE the camera is
// looked at ahead of time: two rules that did (one by how fast what was met came nearer, one by where the camera's
// side would be) kept it off walls as well, and nudged it at parked cars and in bends on the test's street.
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
inline float level(Vec a) { return std::sqrt(a.x * a.x + a.y * a.y); }  // how long it is without its height
inline Vec turned(Vec a, float rad) {  // A turned round the world's up
    const float c = std::cos(rad), s = std::sin(rad);
    return {a.x * c - a.y * s, a.x * s + a.y * c, a.z};
}
inline float bearing(Vec from, Vec to) {  // radians round the world's up from FROM to TO (0: one has no length)
    return std::atan2(from.x * to.y - from.y * to.x, from.x * to.x + from.y * to.y);
}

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
    float lead = 0.1f;    // seconds ahead: the scout looks at the arm as it will be by then too (0: as it is).
                          // (The plugins say 0.12: what the script's ticks and the frames in his game need)
};

struct Tally {  // for the log
    uint32_t looks = 0, rays = 0, failed = 0;
    uint32_t map = 0, vehicles = 0, objects = 0, people = 0, posts = 0;  // looks on which the arm met one
    uint32_t nexts = 0, early = 0;  // looks on which the way to where its end will be was looked along, and was shorter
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
        // how fast the camera's end goes through the world. Evened out, since the rig is the camera's thread's and
        // the vehicle's place the script's: between two looks one may not have moved on, or have moved on twice,
        // and the clock is coarse (the plugins': steps of 16 ms). And one look's word for a leap isn't taken
        // (another view's place, another place in the world): the next look's is. A leap is a speed kJolt off the
        // last. Along the way it goes, as much more as it goes fast: there, one look's speed is anything between
        // none and twice the true one for the reasons above alone
        const bool sound = finite(at) && finite(g.root) && finite(g.top) && finite(g.place);
        const float since = float(ms - looked_) * 0.001f;
        if (!begun_ || !sound) {  // (the first look, or numbers that are none on this one or the last: nothing to go by)
            going_ = came_ = {}, bends_ = spins_ = grows_ = 0, jolted_ = false;
        } else if (since > 0.004f) {  // (two looks at once say nothing new of how it goes)
            const Vec now = ((at + g.place) - (at_ + rig_.place)) * (1 / since);
            const Vec off = now - going_;
            const float fast = length(going_);
            const Vec along = fast > 1 ? going_ * (dot(off, going_) / (fast * fast)) : Vec{};
            if ((length(off - along) > kJolt || length(along) > kJolt + fast) && !jolted_) {
                jolted_ = true;
            } else {
                const float k = share(since, kEven);
                going_ = going_ + (now - going_) * k, jolted_ = false;
                // and where the arm begins, by itself (the vehicle; on foot, where the rig is in the world's own
                // axes, he himself): how fast its way bends, and how fast the arm turns round it and grows. A
                // way that turns faster than kBends doesn't bend: he stopped, or went back the way he came
                const Vec was = came_, arm = g.place - g.top, armWas = rig_.place - rig_.top;
                came_ = came_ + (((at + g.top) - (at_ + rig_.top)) * (1 / since) - came_) * k;
                const float bend = bearing(was, came_) / since;
                bends_ += ((std::fabs(bend) < kBends ? bend : 0.f) - bends_) * k;
                spins_ += (bearing(armWas, arm) / since - spins_) * k;
                grows_ += ((level(arm) - level(armWas)) / since - grows_) * k;
            }
        }
        begun_ = sound, at_ = at, rig_ = g, looked_ = ms;
        if (!sound) return room_;
        const Vec mastV = g.top - g.root, armV = g.place - g.top;
        const float mastL = length(mastV), armL = length(armV);

        // the mast: is there a ceiling between the car and where the arm begins? Looked for now and then, and on every
        // look while there is one
        if (mastL > 0.05f) {
            if (room_.mast < 1 || turn_ % kMastEvery == 1) {
                const float len = mastL + s.skin;
                const float way = freeWay(ray, over_, at + g.root, mastV * (1 / mastL), len, nullptr, 0, ms, false);
                if (way >= 0) room_.mast = way >= len ? 1.f : std::clamp((way - s.skin) / mastL, 0.f, 1.f);
            }
        } else {
            room_.mast = 1;
        }
        const Vec top = at + g.root + mastV * room_.mast;

        const Vec go = going_ * s.lead;    // metres the camera's end goes by then
        const Vec flat = {go.x, go.y, 0};  // (as much of it as keeps its height)
        if (armL > 0.05f) {
            const Vec dir = armV * (1 / armL);
            const Vec* side = s.thin > 0 && length(g.right) > 0.5f ? &g.right : nullptr;
            // the arm, and as much further as its end backs up by then: what is there is that much nearer by then
            const float len = armL + s.skin, ahead = std::clamp(dot(go, dir), 0.f, kAhead);
            const float way = freeWay(ray, arm_, top, dir, len + ahead, side, s.thin, ms, true);
            if (way >= 0) now_ = way - ahead >= len ? 1.f : std::clamp((way - ahead - s.skin) / armL, 0.f, 1.f);
            // the way from the top, where it is now, to where the arm's end will be by then, if that is off the
            // arm's own. It goes through all that the arm passes over until then: what it meets a share F along
            // it, the arm meets a share F along itself, F of the time on. So as much of it as is free is as much
            // of the arm as will be, however fast he goes (at 250 km/h that way goes sideways, or ahead: the end
            // is beside where the top is now by then). At the height it is now: a fall ends when he lands, and
            // a way that grazes the ground is cut short by a hand's width of it. The vehicle's speed is evened
            // out as the end's is, so it is the speed of kEven seconds ago: its way has bent on since, and bends
            // on for half the time looked ahead. The arm turns on, and is as much longer as it grows by then
            const Vec on1 = turned({came_.x * s.lead, came_.y * s.lead, 0}, bends_ * (kEven + s.lead / 2));
            const float flatL = level(armV);
            const Vec out = flatL > 0.1f ? Vec{armV.x / flatL, armV.y / flatL, 0} : Vec{};
            const Vec to = on1 + turned(armV + out * (grows_ * s.lead), std::clamp(spins_ * s.lead, -kTurn, kTurn));
            const float toL = length(to);
            if (length(to - dir * dot(to, dir)) > kOff) {
                const float reach = toL + s.skin;
                const float free = freeWay(ray, next_, top, to * (1 / toL), reach, side, s.thin, ms, false);
                if (free >= 0) then_ = free >= reach ? 1.f : std::clamp(free / toL - s.skin / armL, 0.f, 1.f);
                tally_.nexts++, tally_.early += then_ < now_;
            } else {
                then_ = 1;
            }
            room_.arm = std::min(now_, then_);
        } else {
            room_.arm = now_ = then_ = 1;
        }

        // beside the camera, over it and under it: one side on each look, and one more: the one it rises or falls
        // to, or one that has something near
        if (s.clear > 0 && length(g.right) > 0.5f) {
            const Vec here = at + g.root + mastV * std::min(g.mast, room_.mast) + armV * std::min(g.arm, room_.arm);
            const Vec ways[4] = {g.right, g.right * -1.f, Vec{0, 0, 1}, Vec{0, 0, -1}};
            // (a post beside the camera is one that ends within THIN along the arm, to and fro)
            // (and with no arm to go by, nothing is)
            const Vec along = armL > 0.05f ? armV * (1 / armL) : Vec{};
            const int first = int(turn_ % 4), to = going_.z > kFalls ? 2 : going_.z < -kFalls ? 3 : -1;
            // (beside it: from where it is. Over and under it: from where it will be, and as much further)
            const auto side = [&](int i) {
                const float out = i < 2 ? 0.f : std::min(i == 2 ? go.z : -go.z, kAhead);
                feel(ray, i < 2 ? here : here + flat, ways[i], i, s.clear, out, along, s.thin, ms);
            };
            side(first);
            for (int n = 1; n <= 4; n++) {  // (the one after the last such, round to that one itself)
                const int i = (int(close_) + n) % 4;
                if (i == first || !(seen_[i] || i == to)) continue;
                side(i), close_ = uint8_t(i);
                break;
            }
            room_.push = ways[0] * (need_[1] - need_[0]) + ways[2] * (need_[3] - need_[2]);
        } else {
            room_.push = {};
            for (int i = 0; i < 4; i++) need_[i] = 0, seen_[i] = false, felt_[i] = Felt();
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
    static constexpr float kAhead = 2.f;         // metres: nothing is taken to be nearer by more than this than it is
    static constexpr float kOff = 0.1f;          // metres off the arm's own way: from this on the way to there is looked along
    static constexpr float kTurn = 0.6f;         // radians: the arm isn't taken to turn further than this by then
    static constexpr float kFalls = 2.f;         // metres a second up or down: from this on that side is felt on every look
    static constexpr float kSameBeside = 0.3f;   // metres: beside the camera, a wall this near the last is the same
    static constexpr float kEven = 0.06f;        // seconds its speed is evened out over
    static constexpr float kBends = 6.f;         // radians a second: a way doesn't bend faster than this
    static constexpr float kJolt = 15.f;         // metres a second: a speed this far off the last is a leap, for one look

    template <class Ray> Hit shoot(Ray& ray, Vec from, Vec to) {
        tally_.rays++;
        Hit h = ray(from, to);
        if (h.kind == FAILED) tally_.failed++;
        else if (h.kind != NOTHING && !(h.at >= 0)) h.at = 0;  // (and a NaN)
        return h;
    }

    // How far FROM along DIR is free, LEN at the most. Under 0: nothing new was learned on this look.
    // SIDE: across the way, for telling a post from a wall (none: everything is a wall).
    struct Way {  // what one way remembers from look to look
        float wallTo = -100, postTo = -100;
        uint32_t wallMs = 0, postMs = 0, carSince = 0, carSeen = 0;
        uint64_t car = 0;
    };
    template <class Ray>
    float freeWay(Ray& ray, Way& w, Vec from, Vec dir, float len, const Vec* side, float thin, uint32_t ms, bool count) {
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
                if (h.who != w.car || ms - w.carSeen > kVehicleGap) w.car = h.who, w.carSince = ms;
                w.carSeen = ms;
                return tell(), ms - w.carSince >= kVehicleMs ? to : -1.f;
            } else {
                const bool wall = std::fabs(to - w.wallTo) < kSame && ms - w.wallMs < kSameMs;
                bool post = !wall && side && std::fabs(to - w.postTo) < kSame && ms - w.postMs < kSameMs;
                if (!wall && !post && side) post = isPost(ray, from, dir, to, *side, thin);
                if (!post) return w.wallTo = to, w.wallMs = ms, tell(), to;
                w.postTo = to, w.postMs = ms;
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

    // One side of the camera: how much too near is what is there (need_)? OUT: metres the camera goes to this side
    // by the time looked ahead to, and the ray is as much longer (under 0: it leaves this side, and the ray is as
    // much shorter). A post doesn't count, as it doesn't in the arm's way: asked once for the same wall, not on
    // every look.
    template <class Ray>
    void feel(Ray& ray, Vec from, Vec way, int i, float clear, float out, Vec along, float thin, uint32_t ms) {
        const float reach = clear + out;
        if (reach < 0.02f) {  // (it leaves this side faster than anything there could be too near)
            seen_[i] = false, need_[i] = 0;
            return;
        }
        const Hit h = shoot(ray, from, from + way * reach);
        if (h.kind == FAILED) return;
        bool met = h.kind != NOTHING && h.kind != PED && h.at < reach;
        if (met && thin > 0) {
            Felt& f = felt_[i];
            const bool wall = std::fabs(h.at - f.beside) < kSameBeside && ms - f.ms < kSameMs;
            if (!wall) met = !isPost(ray, from, way, h.at, along, thin);
            if (met) f.beside = h.at, f.ms = ms;
        }
        seen_[i] = met, need_[i] = met ? reach - h.at : 0.f;
    }

    Room room_;
    Rig rig_;
    Vec at_;
    Tally tally_;
    float need_[4] = {};  // metres too close: to the right, to the left, over it, under it
    bool seen_[4] = {};   // something is there, as far as was looked
    struct Felt {  // the wall that a side's ray met lately
        float beside = -100;
        uint32_t ms = 0;
    } felt_[4];
    Vec going_, came_;    // metres a second the camera's end goes through the world, and the vehicle
    float bends_ = 0, spins_ = 0;  // radians a second the vehicle's way bends, and the arm turns (round the world's up)
    float grows_ = 0;              // metres a second the arm grows (without its height)
    Way over_, arm_, next_;       // the mast's way, the arm's, and the one to where its end will be
    float now_ = 1, then_ = 1;    // the share of the arm that is free as it is, and as it will be
    uint32_t turn_ = 0, looked_ = 0;
    int idle_ = 0;
    uint8_t close_ = 0;
    bool begun_ = false, jolted_ = false;  // (begun: the last look's numbers were sound)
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
    float skin = std::numeric_limits<float>::quiet_NaN(), clear = skin, thin = skin, lead = skin;  // (Sizes)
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
        thin_ = pick(s.thin, built_.thin, 0.f, 3.f), lead_ = pick(s.lead, built_.lead, 0.f, 0.4f);
        in_ = pick(s.in, kIn, 0.005f, 0.5f), out_ = pick(s.out, kOut, 0.1f, 5.f), hold_ = pick(s.hold, kHold, 0.f, 3.f);
        kinds_ = s.kinds >= 1 && s.kinds < 4294967296.0 ? static_cast<int>(static_cast<uint32_t>(s.kinds)) : -1;
        const Sizes now = sizes();
        const Pace goes = pace();
        return had.skin != now.skin || had.clear != now.clear || had.thin != now.thin || had.lead != now.lead ||
               went.in != goes.in || went.out != goes.out || went.hold != goes.hold || met != kinds();
    }
    Sizes sizes() const { return {skin_.load(), clear_.load(), thin_.load(), lead_.load()}; }
    Pace pace() const { return {in_.load(), out_.load(), hold_.load()}; }
    int kinds() const { return kinds_.load(); }  // (-1: all)
    // Everything as built?
    bool plain() const {
        const Sizes s = sizes();
        const Pace p = pace();
        return s.skin == built_.skin && s.clear == built_.clear && s.thin == built_.thin && s.lead == built_.lead &&
               p.in == kIn && p.out == kOut && p.hold == kHold && kinds() == -1;
    }

private:
    static float pick(float said, float usual, float low, float high) {
        return std::isfinite(said) ? std::clamp(said, low, high) : usual;
    }
    const Sizes built_;
    std::atomic<float> skin_{0}, clear_{0}, thin_{0}, lead_{0}, in_{kIn}, out_{kOut}, hold_{kHold};
    std::atomic<int> kinds_{-1};
};

}  // namespace roomfx
