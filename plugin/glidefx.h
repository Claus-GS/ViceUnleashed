// The glide from one view to the next, worked out once per drawn frame: the game's finished camera frame in, the same
// frame out, or one on its way to it. For ViceUnleashed.asi and ViceFootCam.asi, which have the same file each.
//
// A change of view is a cut: from one frame to the next the camera is somewhere else, looks another way and has
// another lens. Where the mod itself asked for the change (ALLOW), the picture goes on from where it was instead and
// closes in on the new view over a moment. What is kept is how far the old picture was from the new camera, seen
// from that camera: its place, its turn and its lens. That shrinks to nothing. So the new view is followed from its
// first frame, wherever it goes and however it turns meanwhile, and when the glide is over the frame is the game's
// own again, to the last bit.
//
// A cut that nobody of ours asked for (a scene, a respawn) stays a cut, and ends a glide that is under way. So does
// a change to a view that is very far off: there is nothing to glide between those.
//
// Two views of one thing from different sides (he looked round his car with the drift camera, and gets out): the
// picture goes round that thing to the new view, as far off it as the two are, and not straight across, through the
// car. Where the two look is what they say themselves: the point their lines of sight come closest (ABOUT_).
//
// A change that comes while a glide is still under way goes on from where the picture is, and at the speed it has:
// what is left of the old glide's going is the new one's setting off, so that two changes in a row are one move
// with no stop in it. And where the plugin knows the very frame the view changes on (CUT), that frame is glided
// over whatever its size: a change of a hand's breadth is a twitch too.
//
// The picture's own going is carried on too, where the plugin knows how the new camera goes (KNOWN, GOES): the old
// picture went one way, the new camera goes another, and what is between the two is the speed the glide sets off
// with, any way it points. So the picture neither stops nor starts at a change of view: it goes on as it went, and
// bends over to the new camera's going as it closes in. (Without that word the new camera is taken to go as the old
// one did: two views of one vehicle.) And it goes on turning as it turned over the frame the view changes on.
//
// A camera that is only fast is no change of view. His log, Jan 1, 2:38 and 2:46 AM: in the first second in a boat and
// on a jet ski, while changes were being glided over, he looked to the side with the stick. The camera went round so
// fast that frame after frame was taken for a cut: the picture was held where it was, and as soon as changes were no
// longer glided over the whole rest of the way went by in one frame, 37 and 58 degrees of it. So a frame is a cut only
// where the camera didn't go as it went of late, nor as on the frame before, nor that much faster again; and never
// where the plugin knows that it is the very camera of the frame before (SAME).
//
// A turn on the spot is a change too. His log, Jan 1, 4:03 and 4:05 AM: the game's first person in a helicopter looks
// some 7 degrees elsewhere on its first frame than on its second, and with the picture still 22 m from his eyes that
// turn swung it 2.9 and 3.3 m in one frame, and was taken for how that camera turns. So a turn that the camera didn't
// make of late, nor on the frame before, is glided over with the change it belongs to.
//
// And a camera that turns on the spot goes round nothing. His log, Jan 1, 2:17 PM: he got off a quad at 14 m/s, the
// picture was still 17 m from the game's camera, on the other side of him, and that camera panned 5 degrees in three
// frames. What was left of the way was kept in the camera's axes, so the picture swung along like the end of a pole: its
// going changed by 30 m/s from one frame to the next. So the way left is an arm of its own (ARM_) now. It swings with the
// camera as far as that goes round something as it turns (he looks round with the stick, and is to stay in the middle of
// the picture). What the camera turns on the spot takes the picture's look along at once, and its place bit by bit.
//
// He looks behind (FLIP): in the views the game itself makes of that, from inside and behind an aircraft, it is a cut to a
// view that looks the very other way, and back again. His word, Jan 1, 2:41 PM: "the reverse camera is too aggressive of a
// switch. It needs to be smoother." So with the plugin's word that it is that, the picture turns round there: on the
// spot, or round the aircraft; over his right shoulder, and back the same way. (Where a game should swing there by itself,
// slower than a tenth of a second, that is its own.)
//
// Into first person it goes the other way round (LEAD): the game hides the player's head in that view, so a picture
// that came in from behind after the change would show him without one. So before the game is asked, the picture
// sets off for where the eyes will be, in the view it still has, with all of him in it. The game is asked while it
// is on its way (kLeadAsk of leadTime in), its change comes a frame or a few later, and what is left of the way is
// the glide above, going on at the speed the picture had: one move, with the change of view inside it. It may set off
// while a glide is still under way (he flicks through the views): then it goes on top of that one.
//
// No game code and no Windows here: numbers in, numbers out. Lengths are metres, times seconds, the lens degrees.
// (Nothing here is named far or near: windows.h, which the plugins have, makes those two words vanish.)
#pragma once
#include <algorithm>
#include <cmath>

namespace glidefx {

struct Vec {
    float x = 0, y = 0, z = 0;
    Vec operator+(Vec o) const { return {x + o.x, y + o.y, z + o.z}; }
    Vec operator-(Vec o) const { return {x - o.x, y - o.y, z - o.z}; }
    Vec operator*(float k) const { return {x * k, y * k, z * k}; }
};
inline float dot(Vec a, Vec b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
inline Vec cross(Vec a, Vec b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
inline float length(Vec a) { return std::sqrt(dot(a, a)); }
// The share of the way to go in DT seconds with a time constant of T seconds: the same at any frame rate.
inline float share(float dt, float t) { return t > 1e-4f ? 1 - std::exp(-dt / t) : 1.f; }

// How a glide goes. EVEN: off gently and in gently. ARRIVE: into first person, the same. LEAVE: out of first person,
// where the camera begins inside the player's head: out of it at once (at kLeaveMost, which is the back of his head in
// one frame; his log of Jan 1 had the picture yanked out of a boat at 52 m/s), and in gently. Its turn sets off gently.
enum Shape : int { NONE = 0, EVEN = 1, ARRIVE = 2, LEAVE = 3 };

constexpr float kSeconds = 0.45f;  // a glide's length as the mods come (a short way takes 3/4 of it, a long one 1.5)
constexpr float kFar = 60.f;       // metres: to a view further off than this there is no glide
constexpr float kRound = 0.8f, kRoundAll = 1.3f;  // radians between two views of one thing: from the first on the
                                   // picture goes round it more and more, from the second on all the way
constexpr float kAboutLeast = 1.f, kAboutMost = 40.f, kAboutOff = 2.5f;  // metres: that thing is this far from both
                                   // views, and their lines of sight pass no further than this from each other there
// A big turn takes its time: the picture turns no faster than this on average, radians a second (150 degrees), so a
// glide to a view that looks 120 degrees another way turns for 0.8 s where it was 0.4. Its place is there as before.
// (His word, Dec 31: "every single aspect of every camera needs to be smooth". His log of that day had the picture
// turn at over a thousand degrees a second as he got on a bike in first person. Turns of up to 60 degrees, which is
// all of getting out of a car as he called it "very smooth", go as they did.)
constexpr float kTurnPace = 2.6f;
// What counts as a cut: the camera is this far (metres) from where its going so far leads, and this much of one
// frame's going on top. kCut with the mod's word that a change is coming; kBig without it, or while a glide is on.
constexpr float kCut = 0.15f, kCutPace = 0.15f, kBig = 1.f, kBigPace = 0.5f;
constexpr float kGoesMost = 120.f;  // metres a second over how it went of late: no camera goes faster, so that was a cut
// What counts as a turn on the spot: this far (radians) from where its turning so far leads, and this much of one
// frame's turning on top. No further than kFlip without the plugin's word that he looks behind (FLIP): a view that looks
// the other way all of a sudden is a scene's. With it that is the change, and so is a turning that is faster by kFlipPace
// (radians a second) from one frame to the next; and where neither way round is the shorter by more than kFlipEven, it is
// the one said.
constexpr float kTurnCut = 0.035f, kTurnCutPace = 0.35f, kFlip = 2.2f, kFlipPace = 9.f, kFlipEven = 0.35f;
constexpr float kFlipRest = 0.5f, kFlipLongest = 0.8f;  // (until it turns no faster than this over how it did, and no longer)
constexpr float kFlipLeast = 0.6f;  // ... and of the time half a turn takes, this much however short the way
constexpr float kPi = 3.14159265f;
constexpr float kSpinMost = 6.f;    // radians a second: nor turns faster, for the picture to go on turning so
// A camera goes round something as it turns if its going changes with its turning as for a thing this far off or more,
// metres. The last moments tell (seconds), and where its turning changed by less than this in them (radians a second,
// squared) it is taken to. What it turns on the spot is made up for this quickly, 1 / seconds. An arm up to this long
// (metres) goes along at once all the same, one of twice that not at all: a short one swings by next to nothing, and into
// first person the picture is to stay behind his eyes as he looks round.
constexpr float kRoundLeast = 2.f, kRoundMemory = 0.1f, kRoundUnsure = 0.05f, kFollow = 6.f, kArmShort = 2.f;
constexpr float kLeadCut = 0.4f;    // on the way into first person: the change waited for is this much of the way, or more
constexpr float kLeaveMost = 12.f;  // metres a second the picture sets off at, out of first person
constexpr float kHead = 0.4f;       // metres from the eyes: a picture further off than this is out of the head already

// The way into first person: how long it takes for a glide of SECONDS from WAY metres off, when in it the game is
// asked (a share of that time), how far short of the eyes it stops if the game's change doesn't come (metres, and
// a share of the way when that is more), and no further than kLeadFar to go.
inline float leadTime(float seconds, float way) { return seconds * 0.66f * std::clamp(0.75f + way / 12, 0.75f, 1.5f); }
constexpr float kLeadAsk = 0.6f, kShort = 0.35f, kShortShare = 0.12f, kLeadFar = 40.f;
constexpr float kGoingLeast = 0.4f;  // a glide that goes on from another at speed takes this much of its length at the least
constexpr float kCarryMost = 14.f;   // metres a second: no more of the picture's own going than this is carried on
constexpr float kBackMost = 0.6f, kBackLeast = 0.15f;  // first person not asked for after all: how much nearer the eyes
                                     // the picture may come as it turns round (a share), in no less time than this

// The share of the way that is still to go, U of the glide's time in, for a glide that sets off at M times its
// mean speed (0 to 3): 0 is off gently and in gently, 3 is off at once and in gently.
inline float ease(float m, float u) {
    u = std::clamp(u, 0.f, 1.f);
    return (2 * u - 3) * u * u + 1 - m * u * (u - 1) * (u - 1);
}
// ... and how far a going that is carried on has got, in units of that speed times the glide's time: off at that
// speed, and in gently to nothing.
inline float carried(float u) {
    u = std::clamp(u, 0.f, 1.f);
    return u * (u - 1) * (u - 1);
}
constexpr float kCarriedMost = 4 / 27.f;  // the most of it, a third of the time in
// How fast those two go at U, in units of the glide's time.
inline float easeRate(float m, float u) {
    u = std::clamp(u, 0.f, 1.f);
    return 6 * u * (u - 1) - m * (3 * u - 1) * (u - 1);
}
inline float carriedRate(float u) {
    u = std::clamp(u, 0.f, 1.f);
    return (3 * u - 1) * (u - 1);
}

struct In {
    Vec right, forward, up;  // the camera's axes
    Vec step;                // how far it went since the frame before
    float lens = 50;
    float dt = 0;            // how long that took; 0: the same frame again, or the game is paused
    bool fresh = false;      // nothing is known of the frame before (the first one, or the first after a break)
    int allow = NONE;        // the mod changes the view just now: a cut is glided over, in this shape
    bool cut = false;        // ... and it changes on this very frame, the plugin knows: glided over whatever its size
    bool same = false;       // the very camera of the frame before, the plugin knows: however fast it goes, no change
    bool known = false;      // ... and how the camera it changes to goes, metres a second in the world's axes
    Vec goes;
    float seconds = kSeconds;  // how long a glide takes; 0: none
    float flip = 0;          // he looks behind just now, or ahead again: seconds half a turn takes (0: he doesn't)
    float side = 1;          // ... and which way round: 1, the picture turns to the right; -1, to the left
    bool lead = false;       // first person is about to be asked for: on the way in already
    Vec to;                  // ... to there: from the camera to the eyes that view will have
};

struct Out {
    Vec move;                // metres to put the camera's place on by
    Vec right, forward, up;  // its axes
    float lens = 50;
    bool changed = false;    // false: the frame is left as it came
};

class Glide {
public:
    // Nothing is known of the frames so far. (The counts go on: they are for the log.)
    void reset() {
        const int n = begun_, led = led_;
        const float went = way_;
        *this = Glide();
        begun_ = n, led_ = led, way_ = went;
    }
    bool on() const { return on_; }
    bool leading() const { return lead_; }
    // On the way into first person: is it time to ask the game for it? (Always, when there is no way in.)
    bool asks() const { return !lead_ || idle_ || lt_ >= kLeadAsk * time_; }
    int begun() const { return begun_; }   // how many glides there were, and how many metres the last one went
    float way() const { return way_; }
    float takes() const { return on_ ? std::max({T_, turnT_, lensT_}) : 0.f; }  // how long the one under way takes, seconds
    int led() const { return led_; }       // and how many ways into first person

    Out step(const In& f) {
        Out o;
        o.right = f.right, o.forward = f.forward, o.up = f.up, o.lens = f.lens;
        if (f.fresh || !has_) {
            reset();
            has_ = seed_ = blank_ = true;
            base_[0] = f.right, base_[1] = f.forward, base_[2] = f.up;
            return keep(f, o);
        }
        if (!(f.dt > 0)) {  // the same frame again, or the game is paused: as it was
            const Vec goes = goes_;
            o = put(f, o), goes_ = goes;
            return o;
        }
        const float dt = std::min(f.dt, 0.25f);
        // (a camera on its way round something goes another way on every frame: what it goes by turns with it)
        const Vec before = spin();
        if (dot(before, before) > 1e-4f)
            for (Vec* way : {&vel_, &last_, &last2_}) *way = turned(*way, before * dt);
        now_ = flipped_ ? vel_ : pace();  // (on its way behind him, in a few frames, it goes round: none of that is its going)
        // Does the camera go as it went of late, or as on the frame before, or that much faster again? Then it is only
        // on its way. (A going no camera has is left over from a cut: that one is no measure.)
        // After a cut that wasn't ours, and at the start, nothing is known of how the camera goes: its first step says
        // it, unless no camera goes like that.
        bool small = true, big = true;
        for (const Vec& way : {vel_, last_, again(last_, last2_)}) {
            if (!(length(way - vel_) < kGoesMost)) continue;
            const float pace = length(way) * dt, jump = length(f.step - way * dt);
            small = small && jump > kCut + kCutPace * pace, big = big && jump > kBig + kBigPace * pace;
        }
        if (blank_) small = big = length(f.step) > kGoesMost * dt && length(f.step - last_ * dt) > kBig;
        const bool put_ = big;  // (the vehicle was put somewhere else, and its camera with it: no going to learn)
        if (f.same && !f.cut) small = big = false;
        const Vec turns = (cross(base_[0], f.right) + cross(base_[1], f.forward) + cross(base_[2], f.up)) * (0.5f / dt);
        // ... and does it turn as it turned?
        const float alike = dot(base_[0], f.right) + dot(base_[1], f.forward) + dot(base_[2], f.up);  // (1 + 2 cos)
        bool spun = alike > 1 + 2 * std::cos(kFlip);
        for (const Vec& way : {before, turn_, again(turn_, turn2_)})
            spun = spun && length(turns - way) * dt > kTurnCut + kTurnCutPace * length(way) * dt;
        // He looks behind: a cut, where TURNS can't tell how far, or a swing so fast that it is one; and then all of it, to
        // where the camera turns as it did. (The swing says which way round.)
        const float swings = length(turns - before);
        const bool flips = !blank_ && !f.same && (flipped_ ? alike < 1 || (swings > kFlipRest && flipFor_ < kFlipLongest)
                                                          : f.flip > 0 && (alike < 1 || length(turns - turn_) > kFlipPace));
        if (flips && !flipped_) flipT_ = f.flip, flipFor_ = 0, flipSide_ = alike < 1 ? f.side : turns.z > 0 ? -1.f : 1.f;
        flipped_ = flips, flipFor_ += dt, spun = flips || (spun && !blank_ && !f.same);
        turn2_ = turn_, turn_ = alike < 1 ? before : turns;
        base_[0] = f.right, base_[1] = f.forward, base_[2] = f.up;
        last2_ = last_, last_ = f.step * (1 / dt);
        const bool allowed = (f.allow != NONE || flips) && f.seconds > 0, wanted = f.lead && f.seconds > 0;
        // (the change into first person that is waited for brings the camera to the eyes, or most of the way to them)
        const bool there = wanted && length(f.step - vel_ * dt) > kLeadCut * length(f.to);
        // First person is not asked for after all: back from where the picture is. It goes on a little as it slows
        // down and turns round, by no more than this much of what it was still off his eyes by.
        const bool back = lead_ && !wanted;
        const float room = back ? kBackMost * left_ : 0.f;
        bool cut = false, anew = false;
        const bool second = seed_;  // (the frame before says nothing of how this camera goes)
        if (back) lead_ = false;
        const bool still = seed_ && ours_ && f.seconds > 0;  // the new camera's second frame: a hop on it is of the same change
        if ((allowed && (f.cut || small || spun)) || (still && !big && (small || spun))) {
            // (also while a glide is under way: it goes on from where the picture is, at the speed it has. On the way
            // into first person anything short of the change waited for is glided over under that way, which goes on)
            const bool under = lead_ && !there, out = f.allow == LEAVE && length(under ? under_ : out_) < kHead;
            // (not said how the new camera goes: as a view of the vehicle the old one is of, which turns as that one did)
            const Vec goes = f.known ? f.goes : now_ + cross(before, f.step - now_ * dt);
            // (and it is another camera: what the old one turned on the spot says nothing of it)
            const Vec spot = f.cut || small ? Vec{} : within(spot_, before);
            seconds_ = f.seconds, flip_ = flips ? flipT_ : still ? flip_ : 0.f;
            lead_ = under, roundA_ = roundB_ = 0;
            begin(f, dt, goes, before, spot, out ? kLeaveMost : 0.f, under || !wanted ? kGoingLeast : 0.f, room);
            if (on_ && (!still || f.cut)) begun_++, way_ = length(off_);
            vel_ = goes, seed_ = ours_ = anew = true, blank_ = false, cut = !under;
        } else if (big && !allowed) {
            on_ = false;  // a cut nobody of ours asked for: it stays one
            seed_ = blank_ = cut = anew = true, ours_ = false;
        } else if (small || (f.same && put_)) {
            // a hop nobody of ours asked for, too small to end a glide: it goes into the picture as it is, and the
            // camera's going isn't learned from it (the next frame says how it goes on)
            seed_ = true;
        } else {
            // The frame after a change of ours: this is how the new camera goes, and turns. What the picture went and
            // turned by otherwise is carried on as well: it neither stops nor starts, whatever the two cameras do.
            // (not where it goes as it was taken to: then the glide under way is right as it is)
            if (seed_ && ours_ && (back || length(last_ - vel_) > 0.5f || length(turns - before) > 0.05f))
                begin(f, dt, last_, turns, onSpot(f, dt, turns - before, last_ - vel_), 0, kGoingLeast, room), anew = true;
            vel_ = seed_ ? last_ : vel_ + (last_ - vel_) * share(dt, 0.06f);
            spin2_ = seed_ ? turns : spin_, spin_ = turns;
            seed_ = blank_ = ours_ = false;
        }
        if (back && !anew)
            seconds_ = f.seconds, begin(f, dt, now_ = vel_, spin(), within(spot_, spin()), 0, kGoingLeast, room), anew = true;
        if (cut && (there || !allowed)) {
            spent_ = wanted, lead_ = false;  // the way in ends with the change waited for, or with a cut nobody asked for
        } else if (!wanted) {
            spent_ = false;
        } else if (!lead_ && !spent_) {
            // (also on the frame of another change: the drift camera is let go of for first person)
            lead_ = true, idle_ = false, toKnown_ = false, lt_ = 0, led_++;
            time_ = leadTime(f.seconds, length(f.to));
        }
        if (lead_) lt_ += dt;
        if (on_) {
            t_ += dt, turnt_ += dt;
            if (t_ >= T_ && turnt_ >= std::max(turnT_, lensT_)) on_ = false;
        }
        toKnown_ = toKnown_ && !anew;
        if (!on_) spot_ = follow_ = {}, roundA_ = roundB_ = flip_ = 0;
        else if (!anew) swing(f, dt, !second);
        o = put(f, o);
        to_ = f.to, toKnown_ = lead_;
        return o;
    }

private:
    static Vec world(const In& f, Vec l) { return f.right * l.x + f.forward * l.y + f.up * l.z; }
    Vec held(Vec l) const { return arm_[0] * l.x + arm_[1] * l.y + arm_[2] * l.z; }
    static Vec own(const In& f, Vec v) { return {dot(v, f.right), dot(v, f.forward), dot(v, f.up)}; }
    // E turned by ANGLE about AXIS (a length of 1); and by the turn W is (its length: how far)
    static Vec turned(Vec e, Vec axis, float angle) {
        const float c = std::cos(angle), s = std::sin(angle);
        return e * c + cross(axis, e) * s + axis * (dot(axis, e) * (1 - c));
    }
    static Vec turned(Vec e, Vec w) {
        const float far_ = length(w);
        return far_ > 1e-6f ? turned(e, w * (1 / far_), far_) : e;
    }
    // That much faster again (or slower) than it was: NOW, after WAS. Not the other way: that is what a hop leaves.
    static Vec again(Vec now, Vec was) {
        const Vec next = now * 2 - was;
        return dot(next, now) > 0 ? next : now;
    }
    // The arm goes on by this frame: round with the camera at once, as far as that goes round something; and after what
    // it turned on the spot as by a spring that doesn't swing past.
    // (KNOWN: the frame before says how the camera went.)
    void swing(const In& f, float dt, bool known) {
        spot_ = known ? onSpot(f, dt, turn_ - turn2_, last_ - last2_) : within(spot_, turn_);
        for (Vec& e : arm_) e = turned(e, (turn_ - spot_) * dt);
        const Vec behind = (cross(arm_[0], f.right) + cross(arm_[1], f.forward) + cross(arm_[2], f.up)) * 0.5f;
        const Vec sets = follow_ - behind * kFollow;
        const float keep = std::exp(-kFollow * dt);
        const Vec still = (behind - sets * dt) * keep;
        follow_ = (follow_ - sets * (kFollow * dt)) * keep;
        for (Vec& e : arm_) e = turned(e, behind - still);
    }
    // What of the camera's turning is on the spot, now that it has changed by MORE and its going by WENT: one that goes
    // round something so many metres off goes that much faster, across its view, as it turns faster.
    Vec onSpot(const In& f, float dt, Vec more, Vec went) {
        const Vec across = cross(f.forward, more);  // (for each metre to that thing)
        const float keep = std::exp(-dt / kRoundMemory);
        roundA_ = roundA_ * keep + dot(went, across), roundB_ = roundB_ * keep + dot(across, across);
        const float metres = (roundA_ + kRoundUnsure * 2 * kRoundLeast) / (roundB_ + kRoundUnsure);
        const float part = std::clamp(length(under_) / kArmShort - 1, 0.f, 1.f) * (1 - std::clamp(metres / kRoundLeast, 0.f, 1.f));
        return within(spot_ + more * part, turn_);
    }
    // PART of a turning, where ALL of it has changed: no more than there is now, and not the other way
    static Vec within(Vec part, Vec all) {
        const Vec middle = all * 0.5f, off = part - middle;
        const float most = length(middle), is = length(off);
        return is > most ? middle + off * (most / is) : part;
    }
    // How the arm turns, radians a second
    Vec swinging() const {
        const Vec turns = spin();
        return turns - within(spot_, turns) + follow_;
    }
    // How the camera turns, radians a second about the world's axes: where its last two frames agree on it.
    Vec spin() const {
        const float a = length(spin_), b = length(spin2_);
        return std::max(a, b) < kSpinMost && length(spin_ - spin2_) < 0.35f + 0.5f * std::max(a, b) ? (spin_ + spin2_) * 0.5f
                                                                                                    : Vec{};
    }
    // ... and how it goes: of late; but where its last two frames agree that this has changed, as on the last one (the
    // drift camera eases back to the game's own, say: an average of late is behind that by three frames).
    Vec pace() const {
        const float off = length(last_ - vel_);
        return off > 0.5f + 0.1f * length(vel_) && length(last_ - last2_) < 0.7f * off ? last_ : vel_;
    }
    // The frame goes out as it came
    Out keep(const In& f, Out o) {
        under_ = underGoes_ = out_ = goes_ = turnGoes_ = {}, r_ = f.right, f_ = f.forward, u_ = f.up;
        lensOut_ = f.lens, lensGoes_ = 0;
        return o;
    }
    // ... or with what is left of the glide on it, and on top of that on its way to the eyes of the first person to
    // come: off gently, and in gently to a stop a little short of them, where it stays if the game's change doesn't
    // come. (How fast the picture goes and turns over the camera's own going is kept, for a change that comes meanwhile.)
    Out put(const In& f, Out o) {
        under_ = underGoes_ = turnGoes_ = {}, lensGoes_ = 0;
        if (on_) {
            const float u = t_ / T_, v = turnt_ / turnT_, w = turnt_ / lensT_;
            const float a = angle_ * ease(turnM_, v), aGoes = angle_ * easeRate(turnM_, v) / turnT_;
            const Vec on = turnSide_ * carried(v);
            Vec l = off_ * ease(m_, u) + side_ * carried(t_ / sideT_);
            Vec goes = off_ * (easeRate(m_, u) / T_) + side_ * (carriedRate(t_ / sideT_) / sideT_);
            if (about_ > 0) {
                const Vec at{0, about_, 0}, from = turned(at, axis_, a);
                l = l + at - from, goes = goes - cross(axis_, from) * aGoes;
            }
            under_ = held(l), underGoes_ = held(goes);
            turnGoes_ = world(f, axis_ * aGoes + turnSide_ * (carriedRate(v) / turnT_));
            if (a > 1e-5f || length(on) > 1e-5f) {
                // (the camera's own axes turned by A about the glide's axis, and on by what is carried)
                const auto turn = [&](Vec e) { return world(f, turned(turned(e, axis_, a), on)); };
                o.right = turn({1, 0, 0}), o.forward = turn({0, 1, 0}), o.up = turn({0, 0, 1});
            }
            o.lens = f.lens + lens_ * ease(0, w) + lensSide_ * carried(w);
            lensGoes_ = (lens_ * easeRate(0, w) + lensSide_ * carriedRate(w)) / lensT_;
        }
        out_ = under_, goes_ = underGoes_;
        if (lead_) {
            const Vec to = f.to - under_;
            const float way = length(to), stop = std::max(kShort, kShortShare * way);
            idle_ = !(way > stop + 0.1f) || !(way < kLeadFar) || !(time_ > 0);  // there already, or nothing to go by
            left_ = 0;
            if (!idle_) {
                const float u = std::clamp(lt_ / time_, 0.f, 1.f), all = 1 - stop / way, k = all * (1 - ease(0, u));
                out_ = under_ + to * k, left_ = way * (1 - k);
                goes_ = underGoes_ * (1 - k) + to * (all * 6 * u * (1 - u) / time_);
                // (the eyes are no part of the camera: what they do other than turn with it as if they were)
                if (toKnown_ && f.dt > 0) goes_ = goes_ + ((f.to - to_) * (1 / f.dt) - cross(swinging(), f.to)) * k;
            }
        }
        if (!on_ && !(lead_ && !idle_)) return keep(f, o);
        o.move = out_, o.changed = true;
        r_ = o.right, f_ = o.forward, u_ = o.up, lensOut_ = o.lens;
        return o;
    }
    // A glide from where the picture is to the camera, which goes (GOES, metres a second) and turns (TURNS) as said:
    // on the frame of a change as the plugin knows or as the camera before did, and on the frame after as it does (SPOT of
    // its turning on the spot).
    // What the picture went and turned by over that is carried on. FIRST: it sets off at this much at the least; LEAST:
    // the least of its length it may take, for a short way come to at speed. (This frame's share of what is carried is
    // gone already as this frame leaves: step.) ROOM, if it isn't 0: what is carried on goes no further than that.
    void begin(const In& f, float dt, Vec goes, Vec turns, Vec spot, float first, float least, float room) {
        // (on the way into first person, which goes on, only what a glide under it makes of the picture counts)
        const Vec had = lead_ ? under_ : out_, before = spin(), on = turns * dt;
        const Vec swung = swinging(), swings = turns - spot;  // (the arm so far, and from now on)
        // where the picture was from this camera a frame ago, as the arm swings on by this frame
        const Vec was = turned(had - f.step + goes * dt, swings * dt);
        // The picture's going over the camera's own, there. What of it is the old camera's is a guess from its last few
        // frames: no more of it than kCarryMost.
        Vec over = now_ - goes + cross(swung, turned(had, swung * dt)) - cross(swings, was);
        const float fast = length(over);
        if (!std::isfinite(fast)) over = {};
        else if (fast > kCarryMost) over = over * (kCarryMost / fast);
        Vec rest = turned(lead_ ? underGoes_ : goes_, swung * dt) + over;
        const Vec in[3] = {f.right, f.forward, f.up}, old[3] = {turned(r_, on), turned(f_, on), turned(u_, on)};
        const Vec turnRest = own(f, turnGoes_ + before - turns);
        const float way = length(was), lens = lensOut_ - f.lens;
        // (the turn that takes this camera's axes to the old picture's)
        float m[3][3];
        for (int j = 0; j < 3; j++)
            for (int i = 0; i < 3; i++) m[j][i] = dot(in[j], old[i]);
        const Vec w{(m[2][1] - m[1][2]) / 2, (m[0][2] - m[2][0]) / 2, (m[1][0] - m[0][1]) / 2};
        const float s = length(w), c = (m[0][0] + m[1][1] + m[2][2] - 1) / 2, angle = std::atan2(s, c);
        on_ = false;
        arm_[0] = f.right, arm_[1] = f.forward, arm_[2] = f.up, spot_ = spot, follow_ = {};
        // no glide between those: a cut (round an aircraft, as he looks behind, it may be further: below)
        if (!(way < (flip_ > 0 ? 2 * kAboutMost : kFar)) || !std::isfinite(lens) || !std::isfinite(angle)) return;
        if (way < 0.02f && angle < 0.01f && std::fabs(lens) < 0.2f && length(rest) < 0.3f && length(turnRest) < 0.05f)
            return;  // nothing to speak of
        axis_ = s > 1e-6f ? w * (1 / s) : Vec{0, 0, 1}, angle_ = s > 1e-6f || c < 0 ? angle : 0.f;
        if (c < 0 && s < 1e-3f) {  // (the very opposite way, which says no axis: then it is the line that turn leaves as it is)
            int k = 0;
            for (int i : {1, 2}) k = m[i][i] > m[k][k] ? i : k;
            const auto part = [&](int i) { return m[i][k] + m[k][i] + (i == k ? 2.f : 0.f); };
            axis_ = {part(0), part(1), part(2)};
            axis_ = axis_ * ((axis_.z < 0 ? -1 : 1) / std::max(length(axis_), 1e-6f));
        }
        // (looking behind: round by the side said, where neither is much the shorter)
        if (flip_ > 0 && angle_ > kPi - kFlipEven && axis_.z * flipSide_ < 0) axis_ = axis_ * -1, angle_ = 2 * kPi - angle_;
        lensT_ = seconds_ * std::clamp(0.75f + way / 12, 0.75f, 1.5f), lens_ = lens, lensSide_ = lensGoes_ * lensT_;
        turnt_ = 0, turnM_ = 0;
        // (looking behind, let go of half way or sooner: it turns about no harder than it goes all the way)
        turnT_ = std::max(lensT_, flip_ > 0 ? flip_ * std::max(std::sqrt(angle_ / kPi), kFlipLeast) : angle_ / kTurnPace);
        turnSide_ = split(turnRest, axis_ * angle_, kGoingLeast, turnT_, turnM_);
        // The place. What of its way is round the thing the two views look at goes with the turn; the rest is a way
        // straight across.
        about_ = aboutOf(in[1], old[1], was);
        if (!(way < kFar) && !(about_ > 0)) return;
        off_ = own(f, was), rest = own(f, rest);
        if (about_ > 0) {
            const Vec at{0, about_, 0}, from = turned(at, axis_, angle_);
            off_ = off_ - (at - from), rest = rest + cross(axis_, from) * (angle_ * easeRate(turnM_, 0) / turnT_);
        }
        const float left = length(off_);
        t_ = 0, T_ = seconds_ * std::clamp(0.75f + left / 12, 0.75f, 1.5f);
        m_ = left > 1e-3f ? std::min(first * T_ / left, 3.f) : 0.f;
        side_ = split(rest, off_, least, T_, m_), sideT_ = T_;
        if (const float goesOn = length(side_) * kCarriedMost; room > 0 && goesOn > room) {
            // (no room for that: it slows down faster, and where kBackLeast isn't enough for it, from less)
            sideT_ = T_ * room / goesOn;
            const float less = std::min(sideT_ / kBackLeast, 1.f);
            sideT_ = std::min(std::max(sideT_, kBackLeast), T_), side_ = side_ * (less * sideT_ / T_);
        }
        on_ = true;
    }
    // A way (WAY: from the camera to the picture) that is gone at REST already. What of that is towards the camera is
    // how the glide sets off (M, in units of its mean speed: 3 at the most; a short way come to at speed takes less
    // time for that, down to LEAST of its own). What is left, across the way, away from the camera or too fast for so
    // short a way, is carried as it is, and comes to nothing as the glide does: the answer, times the glide's time.
    static Vec split(Vec rest, Vec way, float least, float& time, float& m) {
        const float far_ = length(way), pace = far_ > 1e-3f ? -dot(rest, way) / far_ : 0.f;
        if (pace > 0) {
            if (pace * time / far_ > 3) time = std::max({3 * far_ / pace, least * time, 0.08f});
            const float sets = std::min(pace * time / far_, 3.f);
            m = std::max(m, sets), rest = rest + way * (sets / time);
        }
        return rest * time;
    }
    // How far along the new view (looking along NOW) the thing is that the old one, at WAS from it and looking along
    // THEN, looks at as well: what the picture goes round. 0: none, or the two look nearly the same way, as all of
    // getting out of a car did that he called "very smooth": straight across.
    float aboutOf(Vec now, Vec then, Vec was) const {
        const float part = std::clamp((angle_ - kRound) / (kRoundAll - kRound), 0.f, 1.f);
        if (!(part > 0)) return 0;
        // (the two points, T along the one and S along the other, that are closest; between views that look right at
        // each other any two are: the ones as far along the one as along the other)
        constexpr float even = 0.05f;
        const float c = dot(now, then) + even, one = 1 + even, a = dot(now, was), b = dot(then, was), d = c * c - one * one;
        if (!(d < -1e-4f)) return 0;
        const float t = (c * b - one * a) / d, s = (one * b - c * a) / d;
        if (!(std::min(t, s) > kAboutLeast) || !(std::max(t, s) < kAboutMost)) return 0;
        return length(now * t - then * s - was) < kAboutOff ? t * part * part * (3 - 2 * part) : 0.f;
    }

    bool has_ = false;   // the frame before this one is known
    bool on_ = false;    // a glide is under way
    bool seed_ = false;  // the next frame's step is the new camera's own going (the frame after a cut)
    bool ours_ = false;  // ... a cut of ours
    bool blank_ = false; // ... or none of ours: nothing is known of that camera, whatever it does is its going
    bool lead_ = false;  // on the way into first person, the game not asked yet (or not there yet)
    bool spent_ = false; // that way ended with a cut: not again until it is asked for anew
    bool idle_ = false;  // ... with nothing to do on it: the camera is at his head already
    float lt_ = 0;       // how long it has been on that way, and how long the way takes
    float time_ = 0;
    float left_ = 0;     // ... and how far the picture was off the eyes on the frame before,
    Vec to_;             // ... and the eyes the camera
    bool toKnown_ = false;
    Vec vel_, now_;      // how the camera in goes, metres a second: of late (and now: pace),
    Vec last_, last2_;   // ... and on each of the last two frames
    Vec base_[3];        // its axes on the frame before, and how it turned on the last two, radians a second
    Vec spin_, spin2_;
    Vec turn_, turn2_;   // (the same on any two frames, a cut's too)
    float seconds_ = kSeconds;  // how long the glide under way was asked to take
    float flip_ = 0, flipSide_ = 1;  // ... and as he looks behind: for half a turn, and which way round
    bool flipped_ = false;           // (the camera was on its way there on the frame before,
    float flipT_ = 0, flipFor_ = 0;  // ... with so long said for half a turn, and for so long now)
    Vec arm_[3];         // the axes the way left is kept in: the new camera's as it began, and they swing with it
    Vec spot_, follow_;  // ... but for what it turns on the spot, radians a second; they come after that this fast
    float roundA_ = 0, roundB_ = 0;  // (what its last frames say of that: onSpot)
    Vec off_;            // the glide: the old picture's place from the new camera, in those axes, as it began
    Vec side_;           // ... and its going that is carried on, times the time that takes
    float t_ = 0, T_ = 0, m_ = 0;  // how long it has gone, how long it takes, how it sets off,
    float sideT_ = 1;    // ... and how long what is carried on takes to come to nothing
    Vec axis_;           // its turn from it: about this axis (in the camera's axes) ...
    float angle_ = 0;    // ... by this much
    Vec turnSide_;       // ... and its turning that is carried on, the same way
    float about_ = 0;    // and round the point this far along the camera's view, metres (0: on the spot)
    float turnt_ = 0, turnT_ = 0, turnM_ = 0;  // (when, as for the place)
    float lens_ = 0;     // and its lens, less the new one: the same, on the turn's clock
    float lensSide_ = 0, lensT_ = 1;
    Vec under_, underGoes_;  // what of the place the glide alone made on the frame before, and how fast that went
    Vec out_, goes_;     // what the place went out with then, over the camera's own, and how fast that went
    Vec turnGoes_;       // and how the picture turned over the camera's own turning
    Vec r_, f_, u_;      // the picture's axes then
    float lensOut_ = 0, lensGoes_ = 0;  // and its lens, and how fast that went over the camera's
    int begun_ = 0, led_ = 0;
    float way_ = 0;
};

}  // namespace glidefx
