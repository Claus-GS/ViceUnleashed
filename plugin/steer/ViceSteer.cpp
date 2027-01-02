// A steering wheel that turns as far as a real car's, and the driver's hands going round with it: the native half, for
// ViceHook 0.24.0 or newer (MIT licence). The same file is in ViceSteering and in ViceUnleashed: change both.
//
// The Lua half (mod/steering.lua) says when the player drives a car and how far its wheel is to turn. What a Lua mod
// can't do is here, in two places of the game's code (build 1.0.2.1):
//   the wheel  The game turns the bone "steeringwheel" of every car by an angle its driver's animation gives it, 135
//              degrees each way at the most. For the player's car that angle is made the bigger one (steerfx.h, Rim).
//   the hands  The game keeps a driver's hands fixed to the rim wherever it is, which is fine up to 135 degrees and
//              wrings his arms beyond. So once the game has posed the player's body, his arms are put where a hand that
//              lets go and takes the rim again would be (steerfx.h, Hands and Arm). Only the arms, only his, and only
//              while the game itself has that hand on the rim: a hand at the gears, the phone or the window stays there.
//
// Nothing is in the game until the player first drives a car with this switched on. From then on it is one look at a
// number for each car's wheel and each body the game poses, and some microseconds for the player's own.
// What is known of the game's code is others' work; the code is ours. NOTICE.md names them.
//
// Messages on ViceHook's event bus:
//   Lua -> plugin  VS_EVENTS "state"   {"on": 1 = he drives a car and the wheel is wanted, "hands": 1 = the hands too,
//                                       "lock": degrees from lock to lock, and steerfx::Tune's numbers by the names in
//                                       onState}: five times a second while he drives, and as anything changes
//                  VS_EVENTS "hello"   {}: asks for the next message
//   plugin -> Lua  VS_EVENTS "plugin"  {"build", "wheel": "" = it works, else why not, "hands": the same}
#ifndef VS_PLUGIN
#define VS_PLUGIN "ViceSteering.asi"
#endif
#ifndef VS_EVENTS
#define VS_EVENTS "vsteer:"
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>

#include "ViceSteer.h"
#include "steerfx.h"
#include "version.h"

namespace {

using steerfx::Bones;
using steerfx::kDeg;
using steerfx::Place;
using steerfx::Vec;

#pragma pack(push, 1)
struct Ent {  // a script entity: two 8-byte cells in GTA VI
    uint64_t a, b;
    bool valid() const { return a || b; }
    bool operator==(const Ent& o) const { return a == o.a && b == o.b; }
};
#pragma pack(pop)
static_assert(sizeof(Ent) == 16, "a script entity is 16 bytes");

using ScriptRegisterFn = void (*)(HMODULE, void (*)());
using ScriptUnregisterFn = void (*)(HMODULE);
using ScriptWaitFn = void (*)(DWORD);
using NativeInitFn = void (*)(uint64_t);
using NativePushFn = void (*)(uint64_t);
using NativeCallFn = uint64_t* (*)();
using EventHandler = void (*)(const char*, const char*, void*);
using EventSubscribeFn = int (*)(HMODULE, const char*, EventHandler, void*);
using EventEmitFn = BOOL (*)(const char*, const char*);
using LogLineFn = void (*)(const char*);
using GameBaseFn = void* (*)();
using MemReadFn = BOOL (*)(const void*, void*, size_t);
using GameVersionFn = uint32_t (*)();
using GameBuildNameFn = int (*)(char*, int);
using HookInstallFn = int (*)(HMODULE, void*, void*, void**, const void*, int);
using HookRemoveFn = BOOL (*)(int);

ScriptRegisterFn pScriptRegister;
ScriptUnregisterFn pScriptUnregister;
ScriptWaitFn pWait;
NativeInitFn pInit;
NativePushFn pPush;
NativeCallFn pCall;
EventSubscribeFn pSubscribe;
EventEmitFn pEmit;
LogLineFn pLog;
GameBaseFn pGameBase;
MemReadFn pMemRead;
GameVersionFn pGameVersion;
GameBuildNameFn pGameBuildName;
HookInstallFn pHookInstall;
HookRemoveFn pHookRemove;
HMODULE g_module;

__attribute__((format(printf, 1, 2))) void log(const char* fmt, ...) {
    if (!pLog) return;
    char line[700] = VS_PLUGIN ": the steering wheel: ";
    const size_t n = strlen(line);
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(line + n, sizeof(line) - n, fmt, ap);
    va_end(ap);
    pLog(line);
}

double seconds() {
    static const double per = [] {
        LARGE_INTEGER f;
        return QueryPerformanceFrequency(&f) && f.QuadPart > 0 ? 1.0 / double(f.QuadPart) : 0.0;
    }();
    LARGE_INTEGER t;
    QueryPerformanceCounter(&t);
    return double(t.QuadPart) * per;
}

struct Lock {  // held for a handful of copies
    std::atomic_flag& f;
    explicit Lock(std::atomic_flag& flag) : f(flag) { while (f.test_and_set(std::memory_order_acquire)) {} }
    ~Lock() { f.clear(std::memory_order_release); }
};

// ---- the game, build 1.0.2.1 ----------------------------------------------------------------------------------------

constexpr uint32_t kBuildStamp = 1794606036u;  // the executable's PE timestamp: Xbox Series 1.0.2.1
constexpr uintptr_t kTurnBone = 0x0528A820;    // turns a vehicle's bone (the vehicle, which bone, axis, angle, ...)
const uint8_t kTurnBoneHead[4] = {0x48, 0x8B, 0x41, 0x20};
constexpr uintptr_t kWheelCall = 0x03D00CA0;   // the call to it that turns the steering wheel
constexpr uint32_t kWheelBone = 0x80;          // "steeringwheel", in the game's own list of a vehicle's bones
constexpr uintptr_t kPosePass = 0x04DA5740;    // poses a skeleton (the skeleton, what the animation gives, where in it)
const uint8_t kPosePassHead[19] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57,
                                   0x55, 0x53, 0x48, 0x81, 0xEC, 0x28, 0x01, 0x00, 0x00};
constexpr uintptr_t kGuidToVehicle = 0x004372D0;  // a vehicle from its script entity
constexpr uintptr_t kEntityRef = 0x0526E340;      // a ped or an object from its own
const uint8_t kEntityRefHead[6] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0xE8};
constexpr uintptr_t kSkeletonOf = 0x04E258A0;  // an entity's skeleton
const uint8_t kSkeletonOfHead[9] = {0x56, 0x48, 0x83, 0xEC, 0x20, 0x48, 0x89, 0xCE, 0xE8};
constexpr size_t kAxes = 0x40;  // in an entity: three axes of four floats, then its place
// In a skeleton: its bones' places; the first part's data; the parents of the bones that clothes bring; how many bones the
// body has, all there are, and how many are posed. In a part's data: the parents.
constexpr size_t kBuffer = 0x00, kData = 0x18, kClothParents = 0x198, kBody = 0x1D0, kAll = 0x1D4, kActive = 0x1D8;
constexpr size_t kParents = 0x40;

// A bone's tag: ElfHash of its name in capitals, as the game makes them
constexpr uint32_t tagOf(const char* s) {
    uint32_t h = 0;
    for (; *s; s++) {
        h = (h << 4) + uint8_t(*s);
        const uint32_t g = h & 0xF0000000u;
        if (g) h ^= g >> 24;
        h &= ~g;
    }
    return h % 0xFE8Fu + 0x170u;
}
static_assert(tagOf("SKEL_HEAD") == 21030, "the head's tag is known");
const uint32_t kArmTags[2][3] = {{tagOf("SKEL_L_UPPERARM"), tagOf("SKEL_L_FOREARM"), tagOf("SKEL_L_HAND")},
                                 {tagOf("SKEL_R_UPPERARM"), tagOf("SKEL_R_FOREARM"), tagOf("SKEL_R_HAND")}};

template <class T>
T at(const void* p, size_t off) {
    T v;
    memcpy(&v, static_cast<const uint8_t*>(p) + off, sizeof(v));
    return v;
}
bool pointer(const void* p) {
    const auto a = reinterpret_cast<uintptr_t>(p);
    return a > 0x10000 && a < 0x800000000000ull;
}

// ---- natives, by the ids in ViceHook's natives.h. Script thread only ------------------------------------------------

Ent entOf(const uint64_t* r) { return r ? Ent{r[0], r[1]} : Ent{}; }
Ent playerPed() { return pInit(0x6471F11FF69D8A77ull), entOf(pCall()); }  // PLAYER::PLAYER_PED_ID
Ent vehicleOf(Ent ped) {
    pInit(0xE5D157829F6B52FEull);  // PED::GET_VEHICLE_PED_IS_USING
    pPush(ped.a), pPush(ped.b), pPush(0);
    return entOf(pCall());
}
Ent driverOf(Ent car) {
    pInit(0x8F49AC9944BF22DDull);  // VEHICLE::GET_PED_IN_VEHICLE_SEAT, seat -1
    pPush(car.a), pPush(car.b), pPush(0xFFFFFFFFull);
    return entOf(pCall());
}
int pedBone(Ent ped, uint32_t tag) {
    pInit(0x41A551CEC0BD72F7ull);  // PED::GET_PED_BONE_INDEX
    pPush(ped.a), pPush(ped.b), pPush(tag);
    const uint64_t* r = pCall();
    return r ? static_cast<int>(*r) : -1;
}
uint32_t joaat(const char* s) {
    uint32_t h = 0;
    for (; *s; s++) h += uint8_t(*s), h += h << 10, h ^= h >> 6;
    h += h << 3, h ^= h >> 11;
    return h + (h << 15);
}
int vehicleBone(Ent car, const char* name) {
    pInit(0x3893EDB145357016ull);  // ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME
    pPush(car.a), pPush(car.b), pPush(joaat(name));
    const uint64_t* r = pCall();
    return r ? static_cast<int>(*r) : -1;
}
bool vectorOf(const uint64_t* r, Vec& v) {
    if (!r) return false;
    float f[3];
    memcpy(f, r, sizeof(f));
    v = {f[0], f[1], f[2]};
    return steerfx::finite(v);
}
bool boneAt(Ent car, int bone, Vec& v) {
    pInit(0xCB97E35A7D305AF1ull);  // ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE
    pPush(car.a), pPush(car.b), pPush(static_cast<uint32_t>(bone));
    return vectorOf(pCall(), v);
}
bool boneTurn(Ent car, int bone, Vec& v) {
    pInit(0x8D09B8C0C54C5889ull);  // how a bone is turned in the world, radians, in the order 2
    pPush(car.a), pPush(car.b), pPush(static_cast<uint32_t>(bone)), pPush(0), pPush(2);
    return vectorOf(pCall(), v);
}

// How the car goes, in its own axes: x to the right, y ahead, m/s
bool motionOf(Ent car, Vec& v) {
    pInit(0x95BE623A0D24F67Eull);  // ENTITY::GET_ENTITY_SPEED_VECTOR
    pPush(car.a), pPush(car.b), pPush(1);
    return vectorOf(pCall(), v) && length(v) < 300;
}

// ---- what the script thread knows, for the game's own threads -------------------------------------------------------

struct Said {  // the mod's word
    bool on = false, hands = false;
    float lead = 1;  // the hands go by where the wheel will be drawn (0: by where it was)
    steerfx::Tune tune;
};
Said g_said;
steerfx::Motion g_motion;  // (with g_said's lock)
std::atomic<ULONGLONG> g_saidAt{0};
steerfx::Wheel g_wheel;  // where it is, in the driver's axes
int g_wheelKnown = 0;    // goes up with each car's; 0: not known
int g_arms[2][3];        // upper arm, forearm, hand: their places in the skeleton
std::atomic_flag g_wordLock = ATOMIC_FLAG_INIT;

std::atomic<void*> g_car{nullptr};       // the vehicle the player drives
std::atomic<uint8_t*> g_skeleton{nullptr};  // and his skeleton
constexpr ULONGLONG kStaleMs = 1000;
bool spoken() { return GetTickCount64() - g_saidAt.load(std::memory_order_relaxed) < kStaleMs; }

// ---- the wheel ------------------------------------------------------------------------------------------------------

using TurnBoneFn = uint64_t (*)(void*, uint32_t, uint32_t, float, uint8_t, uint64_t, uint8_t);
void* g_turnBone;            // the game's own
const void* g_wheelBack;     // where the steering wheel's call comes back to
steerfx::Rim g_rim;          // (the thread that turns the wheel)
void* g_rimCar;
double g_rimWas;
// Of it, for the hands: the angle, its speed, when, and how long a turn lasts
struct Turned {
    float at = 0, speed = 0, every = 0, runs = 0, left = 0, slid = 0;
    double when = -1;
};
Turned g_turned;
std::atomic_flag g_turnedLock = ATOMIC_FLAG_INIT, g_rimBusy = ATOMIC_FLAG_INIT;
std::atomic<uint32_t> g_rimCalls{0}, g_rimRuns{0};
std::atomic<float> g_rimRate{0}, g_fastest{0}, g_sliding{0};  // and the quickest it was turned, the car's speed and slide
std::atomic<float> g_rimGame{0}, g_rimMost{0}, g_rimOwn{0};  // for the log: furthest the game's, ours; the game's whole

float wheelAngle(void* car, float game) {
    if (car != g_car.load(std::memory_order_acquire) || !std::isfinite(game) || std::fabs(game) > 50) return game;
    if (g_rimBusy.test_and_set(std::memory_order_acquire)) return game;
    struct Free { ~Free() { g_rimBusy.clear(std::memory_order_release); } } free_;
    Said said;
    steerfx::Motion motion;
    { Lock l(g_wordLock); said = g_said, motion = g_motion; }
    const double now = seconds();
    if (car != g_rimCar) g_rimCar = car, g_rim.reset(), g_rimWas = now;
    const bool on = said.on && spoken();
    if (!on && g_rim.rests(game)) {
        g_rim.fresh = true;
        return game;
    }
    const float dt = static_cast<float>(now - g_rimWas);
    g_rimWas = now;
    const float to = g_rim.step(game, dt, said.tune, motion, on);
    {
        Lock l(g_turnedLock);
        g_turned = {to, g_rim.speed, dt, g_rim.runs, g_rim.left, g_rim.slid, now};
    }
    g_rimCalls.fetch_add(1, std::memory_order_relaxed);
    if (std::fabs(game) > g_rimGame.load(std::memory_order_relaxed)) g_rimGame.store(std::fabs(game), std::memory_order_relaxed);
    if (std::fabs(to) > g_rimMost.load(std::memory_order_relaxed)) g_rimMost.store(std::fabs(to), std::memory_order_relaxed);
    g_rimOwn.store(g_rim.most, std::memory_order_relaxed);
    const float rate = std::fabs(g_rim.speed);
    if (rate > g_rimRate.load(std::memory_order_relaxed)) g_rimRate.store(rate, std::memory_order_relaxed);
    if (g_rim.runs > 0.5f) g_rimRuns.fetch_add(1, std::memory_order_relaxed);
    return to;
}

__attribute__((noinline)) uint64_t hkTurnBone(void* car, uint32_t bone, uint32_t axis, float angle, uint8_t a5, uint64_t a6, uint8_t a7) {
    if (bone == kWheelBone && __builtin_return_address(0) == g_wheelBack) angle = wheelAngle(car, angle);
    return reinterpret_cast<TurnBoneFn>(__atomic_load_n(&g_turnBone, __ATOMIC_ACQUIRE))(car, bone, axis, angle, a5, a6, a7);
}

// ---- the hands ------------------------------------------------------------------------------------------------------

using PosePassFn = void (*)(uint8_t*, void*, void*, void*);
void* g_posePass;

struct Driver {  // (one thread at a time: g_driverBusy)
    uint8_t* skeleton = nullptr;
    int bones = 0, wheel = 0;
    bool usable = false;
    steerfx::Arm arm[2];
    steerfx::Hands hands;
    struct Side {
        float held = 0, away = 0, steady = 0, share = 0;  // seconds the game's hand is on the rim, off it, and still
        Vec was;
        bool on = false, wrote = false;
        float rests = 0;  // seconds the game's hand lies still somewhere, and where
        Vec lies;
        bool fetched = false;  // and was taken from there to help
        Place last;  // what was written for the hand: the game doesn't pose him afresh on every pass
    } side[2];
    steerfx::Rounds rounds;  // of the left hand
    steerfx::Wheel found;    // the wheel it goes round, if that is known
    Vec before;              // where it was taken to be until then
    float foundShare = -1;   // and how much of the way there we are (-1: not known)
    double when = -1;
    bool pair = false;  // the right hand has the left one's hold, mirrored
    int looks = 0;
    bool busy = false;  // the turn needs both hands
    float calm = 0;
};
Driver g_driver;
Vec g_offBones;  // how far the last car's wheel was from where its bones have it: the next one's is the same, to begin with
std::atomic_flag g_driverBusy = ATOMIC_FLAG_INIT;
enum Odd : int { FINE, NO_WHEEL, NO_ARMS, LAYOUT, FAR_OFF, ODDS };
const char* const kOdd[ODDS] = {"", "this car's wheel isn't where a driver has one", "his arms' bones weren't found",
                                "his bones don't read as they should", "the wheel hasn't been turned by the mod"};
struct Tally {
    std::atomic<uint32_t> passes{0}, posed{0}, again{0}, learnt{0}, taken{0}, slipped{0}, odd[ODDS];
    std::atomic<int> last{FINE};
    std::atomic<double> cost{0};
    std::atomic<float> home[2], off[2];
} g_tally;
void odd(Odd why) {
    g_tally.odd[why].fetch_add(1, std::memory_order_relaxed);
    g_tally.last.store(why, std::memory_order_relaxed);
}

// A bone's place from its parent's, as the game wrote both: are they what they are taken for?
bool reads(const Bones& s, int bone, int parent) {
    const Place p = Bones::read(s.object(parent)) * Bones::read(s.local(bone)), is = Bones::read(s.object(bone));
    return steerfx::finite(is.t) && steerfx::length(p.t - is.t) < 0.02f && steerfx::length(is.t) < 3;
}

void driverPosed(uint8_t* skeleton) {
    if (g_driverBusy.test_and_set(std::memory_order_acquire)) return;
    struct Free { ~Free() { g_driverBusy.clear(std::memory_order_release); } } free_;
    const double now = seconds();
    Driver& d = g_driver;
    Said said;
    steerfx::Wheel wheel;
    int known, ids[2][3];
    {
        Lock l(g_wordLock);
        said = g_said, wheel = g_wheel, known = g_wheelKnown;
        memcpy(ids, g_arms, sizeof(ids));
    }
    g_tally.passes.fetch_add(1, std::memory_order_relaxed);
    const Bones s{at<uint8_t*>(skeleton, kBuffer), at<int32_t>(skeleton, kActive)};
    const int body = at<int32_t>(skeleton, kBody), all = at<int32_t>(skeleton, kAll);
    if (!pointer(s.at) || s.n < 20 || s.n > 4096 || body < 20 || body > all || all > 4096) return odd(LAYOUT);
    if (!known) return odd(NO_WHEEL);
    if (skeleton != d.skeleton || s.n != d.bones || known != d.wheel) {
        d = Driver();
        d.skeleton = skeleton, d.bones = s.n, d.wheel = known;
        const auto* data = at<uint8_t*>(skeleton, kData);
        const auto* parents = pointer(data) ? at<int16_t*>(data, kParents) : nullptr;
        const auto* cloth = at<uint16_t*>(skeleton, kClothParents);
        const auto parentOf = [&](int b) -> int {
            if (b < body) return parents[b];
            if (!pointer(cloth)) return -1;
            const uint16_t p = cloth[b - body];
            return p < s.n && p != b ? p : -1;
        };
        d.usable = pointer(parents);
        for (int k = 0; k < 2 && d.usable; k++)
            d.usable = d.arm[k].find(s.n, ids[k][0], ids[k][1], ids[k][2], parentOf);
    }
    if (!d.usable) return odd(NO_ARMS);
    const float dt = d.when < 0 ? 0.f : static_cast<float>(std::clamp(now - d.when, 0.0, 0.1));
    d.when = now;

    Turned rim;
    { Lock l(g_turnedLock); rim = g_turned; }
    const double age = now - rim.when;
    const bool live = said.on && said.hands && spoken() && rim.when >= 0 && age < 0.5;
    if (rim.when < 0) odd(FAR_OFF);
    // The body is posed before the car's wheel is turned, or after: where the wheel will be in this picture
    float turned = rim.at;
    if (said.lead > 0 && age > 0.7 * double(rim.every)) turned += rim.speed * std::min(rim.every, 0.05f) * said.lead;

    const steerfx::Wheel bones = wheel;  // (as the car's bones have it)
    wheel.middle = wheel.middle + g_offBones;
    if (d.foundShare >= 0) {
        const bool moves = d.foundShare < 1;
        d.foundShare = std::min(1.f, d.foundShare + dt);
        const float k = steerfx::smooth(d.foundShare);
        wheel = {steerfx::mix(d.before, d.found.middle, k), steerfx::unit(steerfx::mix(bones.axis, d.found.axis, k))};
        if (d.foundShare >= 1) g_offBones = d.found.middle - bones.middle;
        if (moves && d.pair) d.arm[1].mirror(s, wheel, d.arm[0]);
    }
    wheel.middle = wheel.middle + wheel.up() * said.tune.up + wheel.right() * said.tune.right;
    for (auto& a : d.arm) if (a.learnt) a.round = wheel.round(a.palm);

    // A lot to turn, or a slide: that takes both hands, and a hand that lies about is fetched
    if (std::fabs(rim.at) > 60 * kDeg || rim.slid > 0.4f) d.busy = true, d.calm = 0;
    else if (std::fabs(rim.at) < 25 * kDeg && (d.calm += dt) > 2) d.busy = false;

    bool on[2], fresh[2];
    for (int k = 0; k < 2; k++) {
        auto& side = d.side[k];
        steerfx::Arm& arm = d.arm[k];
        if (!reads(s, arm.upper, arm.collar)) return odd(LAYOUT);
        const Place hand = Bones::read(s.object(arm.hand));
        if (!steerfx::finite(hand.t)) return odd(LAYOUT);
        fresh[k] = !(side.wrote && memcmp(&hand, &side.last, sizeof(hand)) == 0);
        if (fresh[k]) {
            // (the wheel far round, the game's own arm is wrung and its hand comes off it: it is still his to steer with)
            const bool far_ = std::fabs(rim.at) > 120 * kDeg && rim.when >= 0 && age < 0.5;
            const bool holds = wheel.holds(hand.t, !side.on ? 0.f : far_ ? 0.14f : 0.07f);
            side.held = holds ? side.held + dt : 0, side.away = holds ? 0 : side.away + dt;
            if (side.held > 0.12f) side.on = true;
            if (side.away > (far_ ? 0.4f : 0.12f)) side.on = false;
            side.steady = steerfx::length(hand.t - side.was) < 0.015f ? side.steady + dt : 0;
            if (side.steady == 0) side.was = hand.t;
            const float gone = steerfx::length(hand.t - side.lies);
            side.rests = gone < (side.fetched ? 0.10f : 0.04f) ? side.rests + dt : 0;
            if (side.rests == 0) side.lies = hand.t;
            side.fetched = d.busy && !side.on && side.rests > 0.6f;
            // Once a wheel: where its middle is, from the fingers of the game's own hand going round with it
            if (k == 0 && d.foundShare < 0 && side.on && age < 0.5 && std::fabs(rim.at) < 150 * kDeg) {
                auto& r = d.rounds;
                r.look(bones, arm.grip(s));
                if (r.looks % 40 == 0 && r.fit(bones, d.found)) {
                    d.foundShare = 0, d.before = wheel.middle;
                    const Vec by = d.found.middle - bones.middle;
                    log("from the way his left fingers go round, its middle is %.3f m to the right of the bone's and %.3f above it, and its column leans %.0f degrees",
                        double(dot(by, bones.right())), double(dot(by, bones.up())), double(std::asin(std::clamp(d.found.axis.z, -1.f, 1.f)) / kDeg));
                }
                if (d.foundShare < 0 && (r.looks == 1200 || r.looks == 6000)) {  // (why not: for the next build)
                    char where[420] = "";
                    size_t n = 0;
                    for (int b = 0; b < steerfx::Rounds::kBins && n + 24 < sizeof(where); b++) {
                        const Vec p = r.at[b] * 1000;
                        if (r.have[b]) n += size_t(snprintf(where + n, sizeof(where) - n, " %.0f,%.0f,%.0f", double(p.x), double(p.y), double(p.z)));
                    }
                    log("his left fingers don't go round a circle yet, so its middle is the bone's (mm:%s)", where);
                }
            }
            // The wheel straight and his hand at rest on it: that is how he holds it
            if (side.on && side.steady > 0.25f && std::fabs(rim.at) < 4 * kDeg && std::fabs(rim.speed) < 15 * kDeg &&
                rim.when >= 0 && age < 0.5 && wheel.holds(hand.t)) {
                const bool first = !arm.learnt;
                if (k == 0 || !d.pair) arm.learn(s, wheel, first ? 1.f : std::min(1.f, 2 * dt));
                // The game often has his right hand only lie there, limp. The left one truly holds the wheel: both do as that
                if (k == 0 && arm.learnt && (!d.pair || ++d.looks % 30 == 0)) {
                    const bool was = d.pair;
                    d.pair = d.arm[1].mirror(s, wheel, arm);
                    if (d.pair != was || first) log("his right hand %s", d.pair ? "holds it as the left one does" : "can't be made like the left one: it is as the game has it");
                }
                if (first && arm.learnt) g_tally.learnt.fetch_add(1, std::memory_order_relaxed);
                g_tally.home[k].store(arm.round, std::memory_order_relaxed);
                g_tally.off[k].store(wheel.out(arm.palm), std::memory_order_relaxed);
            }
        } else {
            g_tally.again.fetch_add(1, std::memory_order_relaxed);
        }
        const bool want = live && (side.on || side.fetched) && arm.learnt;
        side.share = std::clamp(side.share + (want ? dt : -dt) / 0.35f, 0.f, 1.f);
        on[k] = arm.learnt && (want || side.share > 0);
    }
    // (the game has some drivers lounge, a hand on top of the wheel. To steer it takes both, between 10 and 9, 2 and 3)
    d.hands.rest(std::clamp(d.arm[0].learnt ? d.arm[0].round : -80 * kDeg, -95 * kDeg, -65 * kDeg),
                 std::clamp(d.arm[1].learnt ? d.arm[1].round : 80 * kDeg, 65 * kDeg, 95 * kDeg));
    const uint32_t took = d.hands.taken, slid = d.hands.slipped;
    d.hands.step(turned, dt, said.tune, on, rim.runs, rim.left, rim.slid);
    g_tally.taken.fetch_add(d.hands.taken - took, std::memory_order_relaxed);
    g_tally.slipped.fetch_add(d.hands.slipped - slid, std::memory_order_relaxed);
    for (int k = 0; k < 2; k++) {
        auto& side = d.side[k];
        const float share = steerfx::smooth(side.share);
        if (!on[k] || share <= 0) {
            side.wrote = false;
            continue;
        }
        if (!fresh[k] && share < 1) continue;  // (half way between ours and the game's: and the game's isn't here)
        const auto& h = d.hands.hand[k];
        // (the rim running through it, the hand is a little off it)
        const float off = std::max(h.lifted() * said.tune.lift, d.hands.open[k] * 0.012f);
        if (d.arm[k].pose(s, d.arm[k].goal(wheel, h.at, off, said.tune.wrist, h.across() - said.tune.out / std::max(0.05f, wheel.out(d.arm[k].palm))), share, d.hands.raise[k] * said.tune.elbow)) {
            side.wrote = true, side.last = Bones::read(s.object(d.arm[k].hand));
            g_tally.posed.fetch_add(1, std::memory_order_relaxed);
        }
    }
    const double took_ = (seconds() - now) * 1e6, was = g_tally.cost.load(std::memory_order_relaxed);
    g_tally.cost.store(was + (took_ - was) * 0.02, std::memory_order_relaxed);
}

void hkPosePass(uint8_t* skeleton, void* frame, void* places, void* more) {
    reinterpret_cast<PosePassFn>(__atomic_load_n(&g_posePass, __ATOMIC_ACQUIRE))(skeleton, frame, places, more);
    if (skeleton && skeleton == g_skeleton.load(std::memory_order_acquire)) driverPosed(skeleton);
}

// ---- the hooks ------------------------------------------------------------------------------------------------------

const char *g_wheelWhy, *g_handsWhy;  // why it doesn't work (plain words, no quotes); null: it does, or wasn't tried yet
int g_wheelHook, g_handsHook;
bool g_tried;

bool knownBuild(char* said, size_t cap) {
    const uint32_t stamp = pGameVersion ? pGameVersion() : 0;
    char name[64] = "";
    if (pGameBuildName) pGameBuildName(name, static_cast<int>(sizeof(name)) - 1);
    name[sizeof(name) - 1] = 0;
    snprintf(said, cap, "%s, timestamp %u", name[0] ? name : "a build ViceHook has no name for", static_cast<unsigned>(stamp));
    return stamp == kBuildStamp || strstr(name, "1.0.2.1") != nullptr;
}
bool begins(const uint8_t* fn, const uint8_t* head, size_t n) {
    uint8_t b[32];
    return n <= sizeof(b) && pMemRead(fn, b, n) && memcmp(b, head, n) == 0;
}
int hook(uint8_t* fn, void* detour, void** original, const uint8_t* head, size_t n) {
    const int id = pHookInstall(g_module, fn, detour, original, head, static_cast<int>(n));
    if (id && !__atomic_load_n(original, __ATOMIC_ACQUIRE)) {
        if (pHookRemove) pHookRemove(id);
        return 0;
    }
    return id;
}
const char* const kTaken = "another mod works it already, or this game build has it elsewhere";

void sayPlugin() {
    char json[400];
    snprintf(json, sizeof(json), "{\"build\":\"%s\",\"wheel\":\"%s\",\"hands\":\"%s\"}", MG_VERSION_STR,
             g_wheelWhy ? g_wheelWhy : "", g_handsWhy ? g_handsWhy : "");
    pEmit(VS_EVENTS "plugin", json);
}

// Once a load, as he first drives
void hookAll() {
    if (g_tried) return;
    g_tried = true;
    char said[128];
    uint8_t* base = pGameBase ? static_cast<uint8_t*>(pGameBase()) : nullptr;
    if (!pHookInstall || !pMemRead || !base) {
        g_wheelWhy = g_handsWhy = "this ViceHook is too old for it";
    } else if (!knownBuild(said, sizeof(said))) {
        log("it is known in game build 1.0.2.1 only, and ViceHook says this is %s", said);
        g_wheelWhy = g_handsWhy = "this game build isn't 1.0.2.1, the one it is known in";
    } else {
        uint8_t call[5];
        int32_t rel = 0;
        const bool seen = pMemRead(base + kWheelCall, call, sizeof(call));
        if (seen) memcpy(&rel, call + 1, 4);
        g_wheelBack = base + kWheelCall + 5;
        if (!seen || call[0] != 0xE8 || int64_t(kWheelCall) + 5 + rel != int64_t(kTurnBone) ||
            !begins(base + kTurnBone, kTurnBoneHead, sizeof(kTurnBoneHead)))
            g_wheelWhy = kTaken;
        else if (!(g_wheelHook = hook(base + kTurnBone, reinterpret_cast<void*>(&hkTurnBone), &g_turnBone, kTurnBoneHead, sizeof(kTurnBoneHead))))
            g_wheelWhy = "ViceHook refused its hook (ViceHook.log says why)";
        if (g_wheelWhy)
            g_handsWhy = "the wheel itself can't be turned";
        else if (!begins(base + kPosePass, kPosePassHead, sizeof(kPosePassHead)) ||
                 !begins(base + kEntityRef, kEntityRefHead, sizeof(kEntityRefHead)) ||
                 !begins(base + kSkeletonOf, kSkeletonOfHead, sizeof(kSkeletonOfHead)))
            g_handsWhy = kTaken;
        else if (!(g_handsHook = hook(base + kPosePass, reinterpret_cast<void*>(&hkPosePass), &g_posePass, kPosePassHead, sizeof(kPosePassHead))))
            g_handsWhy = "ViceHook refused its hook (ViceHook.log says why)";
    }
    log("%s%s; the hands %s%s", g_wheelWhy ? "it stays the game's: " : "it is the mod's to turn", g_wheelWhy ? g_wheelWhy : "",
        g_handsWhy ? "stay the game's: " : "too", g_handsWhy ? g_handsWhy : "");
    sayPlugin();
}

// ---- the script -----------------------------------------------------------------------------------------------------

double field(const char* json, const char* key, double fallback) {
    char k[32];
    snprintf(k, sizeof(k), "\"%s\":", key);
    const char* p = strstr(json, k);
    if (!p) return fallback;
    char* end = nullptr;
    const double v = strtod(p + strlen(k), &end);
    return end != p + strlen(k) && std::isfinite(v) ? v : fallback;
}

void onState(const char*, const char* json, void*) {
    if (!json) return;
    const steerfx::Tune plain;
    const auto f = [&](const char* key, float own, double low, double high, float unit = 1) {
        return static_cast<float>(std::clamp(field(json, key, double(own / unit)), low, high)) * unit;
    };
    Said w;
    w.on = field(json, "on", 0) > 0, w.hands = field(json, "hands", 0) > 0;
    w.lead = f("lead", 1, 0, 2);
    steerfx::Tune& t = w.tune;
    t.lock = f("lock", plain.lock * 2, 180, 1440, kDeg) / 2;
    t.calm = f("calm", plain.calm, 60, 3600, kDeg), t.brisk = std::max(t.calm, f("brisk", plain.brisk, 60, 3600, kDeg));
    t.slide = f("slide", plain.slide, 60, 3600, kDeg), t.back = f("back", plain.back, 60, 3600, kDeg);
    t.quickness = f("quickness", plain.quickness, 3, 40), t.grip = f("grip", plain.grip, 0, 1);
    t.guide = f("guide", plain.guide, 0, 1), t.steady = f("steady", plain.steady, 0, 40, kDeg);
    t.up = f("up", 0, -0.15, 0.15), t.right = f("right", 0, -0.15, 0.15), t.out = f("out", 0, -0.1, 0.1);
    t.life = f("life", plain.life, 0, 10, kDeg), t.elbow = f("elbow", plain.elbow, 0, 90, kDeg);
    t.over = f("over", plain.over, 40, 175, kDeg), t.under = f("under", plain.under, 20, 120, kDeg);
    t.takeOver = std::min(f("take_over", plain.takeOver, 0, 150, kDeg), t.over - 10 * kDeg);
    t.takeUnder = std::min(f("take_under", plain.takeUnder, -30, 100, kDeg), t.under - 10 * kDeg);
    t.move = f("move", plain.move, 0.05, 1.5), t.quick = std::min(f("quick", plain.quick, 0.03, 1.5), t.move);
    t.lift = f("lift", plain.lift, 0, 0.2), t.wrist = f("wrist", plain.wrist, 0, 150, kDeg);
    t.settle = f("settle", plain.settle, 0.05, 10);
    { Lock l(g_wordLock); g_said = w; }
    g_saidAt.store(GetTickCount64(), std::memory_order_relaxed);
}
void onHello(const char*, const char*, void*) { sayPlugin(); }

struct Frame {  // an entity's axes and place in the world
    Vec x, y, z, at;
    Vec in(Vec v) const { return {dot(v, x), dot(v, y), dot(v, z)}; }
};
bool frameOf(const uint8_t* entity, Frame& f) {
    struct { float r[4], f[4], u[4], p[3]; int16_t sx, sy; } m;
    static_assert(sizeof(m) == 0x40, "three axes and a packed place");
    if (!pMemRead(entity + kAxes, &m, sizeof(m))) return false;
    f.x = {m.r[0], m.r[1], m.r[2]}, f.y = {m.f[0], m.f[1], m.f[2]}, f.z = {m.u[0], m.u[1], m.u[2]};
    f.at = {m.p[0] + 32.f * float(m.sx), m.p[1] + 32.f * float(m.sy), m.p[2]};
    for (const Vec& a : {f.x, f.y, f.z}) if (!(std::fabs(length(a) - 1) < 0.1f)) return false;
    return steerfx::finite(f.at);
}

// Where the car's wheel is, from its driver: looked at several times and the middle one of each number taken, as the car
// and its driver are moved one after the other. Standing nearly still is best, and looked for anew then.
struct Finder {
    static constexpr int kLooks = 7;
    Ent car{}, ped{};
    int bone = -1, n = 0;
    bool slow = false, done = false, said = false;
    float v[6][kLooks];
    Vec last{};
    double when = -1;

    void look(Ent c, Ent p, const uint8_t* body, double now) {
        if (!(c == car) || !(p == ped)) {
            *this = Finder();
            car = c, ped = p;
            bone = vehicleBone(c, "steeringwheel");
            if (bone < 0) bone = vehicleBone(c, "steering_wheel");
            Lock l(g_wordLock);
            g_wheelKnown = 0;
        }
        if (bone < 0) {
            if (!said) said = true, log("this car names no steering wheel: the hands stay the game's");
            return;
        }
        if (done && slow) return;
        Frame f;
        Vec mid, turn;
        if (!frameOf(body, f) || !boneAt(c, bone, mid) || !boneTurn(c, bone, turn)) return;
        const float speed = when >= 0 && now > when ? length(f.at - last) / static_cast<float>(now - when) : 1e9f;
        last = f.at, when = now;
        const bool still = speed < 1;
        if (done && !still) return;
        if (still && !slow) slow = true, n = 0;
        if (!still && slow) return;
        mid = f.in(mid - f.at);
        // (the column: away from him, and down if anything)
        Vec ahead = f.in({-std::sin(turn.z) * std::cos(turn.x), std::cos(turn.z) * std::cos(turn.x), std::sin(turn.x)});
        const bool read = ahead.y > 0.3f && std::fabs(ahead.x) < 0.3f && ahead.z > -0.95f && ahead.z < 0.2f;
        if (!read) ahead = {0, std::cos(25 * kDeg), -std::sin(25 * kDeg)};
        const float s[6] = {mid.x, mid.y, mid.z, -ahead.x, -ahead.y, -ahead.z};
        for (int i = 0; i < 6; i++) v[i][n] = s[i];
        if (++n < kLooks) return;
        float m[6];
        for (int i = 0; i < 6; i++) std::nth_element(v[i], v[i] + kLooks / 2, v[i] + kLooks), m[i] = v[i][kLooks / 2];
        n = 0, done = true;
        steerfx::Wheel w{{m[0], m[1], m[2]}, steerfx::unit(Vec{m[3], m[4], m[5]})};
        const bool sane = w.sane();
        log("%s (%.2f, %.2f, %.2f) m from him, its column leaning %.0f degrees%s%s", slow ? "its middle is" : "on the move its middle is about",
            double(m[0]), double(m[1]), double(m[2]), double(std::asin(std::clamp(m[5], -1.f, 1.f)) / kDeg),
            read ? "" : " (a guess)", sane ? "" : ": not where a driver's own wheel is, so the hands stay the game's");
        static int count;
        Lock l(g_wordLock);
        if (sane) g_wheel = w, g_wheelKnown = ++count;
        else g_wheelKnown = 0;
    }
} g_finder;

void letGo() {
    g_car.store(nullptr, std::memory_order_release), g_skeleton.store(nullptr, std::memory_order_release);
}

void sayDrive(ULONGLONG now, bool over) {
    static ULONGLONG saidAt;
    static uint32_t calls, posed;
    Tally& t = g_tally;
    const uint32_t c = g_rimCalls.load(), p = t.posed.load();
    if (c == calls && p == posed) return saidAt = over ? 0 : now, void();
    if (!saidAt) saidAt = now;
    if (!over && now - saidAt < (calls ? 60000u : 15000u)) return;
    const double span = std::max(1.0, double(now - saidAt) / 1000);
    log("turned %.0f times a second, to %.0f degrees at the most where the game's own went %.0f (of %.0f)", (c - calls) / span,
        double(g_rimMost.exchange(0) / kDeg), double(g_rimGame.exchange(0) / kDeg), double(g_rimOwn.load() / kDeg));
    log("its quickest was %.0f degrees a second; it ran through his hands on %u turns; the car did %.0f km/h at the most, and %s",
        double(g_rimRate.exchange(0) / kDeg), g_rimRuns.exchange(0), double(g_fastest.exchange(0) * 3.6f),
        g_sliding.exchange(0) > 0.4f ? "slid" : "didn't slide");
    const int last = t.last.exchange(FINE);
    log("the hands: %u passes, %u arms posed (%u on a pose of ours), taken anew %u times, slipped on %u; how he holds it was "
        "learnt %u times: at %.0f and %.0f degrees, %.2f and %.2f m out; %.1f us a pass%s%s",
        t.passes.exchange(0), p - posed, t.again.exchange(0), t.taken.exchange(0), t.slipped.exchange(0), t.learnt.load(),
        double(t.home[0].load() / kDeg), double(t.home[1].load() / kDeg), double(t.off[0].load()), double(t.off[1].load()),
        t.cost.load(), last ? "; not posed: " : "", kOdd[last]);
    saidAt = over ? 0 : now, calls = c, posed = p;
}

// How long to wait for the next look
DWORD scriptTick(ULONGLONG now) {
    static bool driving;
    bool on;
    { Lock l(g_wordLock); on = g_said.on; }
    const auto stop = [&]() -> DWORD {
        if (driving) driving = false, sayDrive(now, true);
        // (the wheel is the game's again once it has turned back to it: that car is known for as long)
        if (g_car.load() && now - g_saidAt.load() > 3000) letGo();
        else g_skeleton.store(nullptr, std::memory_order_release);
        return 100;
    };
    if (!on || !spoken()) return stop();
    hookAll();
    if (g_wheelWhy) return 1000;
    auto* base = static_cast<uint8_t*>(pGameBase());
    const Ent me = playerPed(), car = me.valid() ? vehicleOf(me) : Ent{};
    if (!car.valid() || !(driverOf(car) == me)) return letGo(), stop();
    void* vehicle = reinterpret_cast<void* (*)(const Ent*)>(base + kGuidToVehicle)(&car);
    if (!pointer(vehicle)) return letGo(), stop();
    driving = true;
    g_car.store(vehicle, std::memory_order_release);
    sayDrive(now, false);
    Vec goes;
    steerfx::Motion motion;
    if (motionOf(car, goes)) motion = {goes.y, goes.x};
    { Lock l(g_wordLock); g_motion = motion; }
    g_fastest = std::max(g_fastest.load(), motion.speed()), g_sliding = std::max(g_sliding.load(), motion.sliding());
    if (g_handsWhy) return 50;
    auto* body = static_cast<uint8_t*>(reinterpret_cast<void* (*)(const Ent*)>(base + kEntityRef)(&me));
    if (!pointer(body)) return g_skeleton.store(nullptr), 50;
    g_finder.look(car, me, body, seconds());
    auto* skeleton = static_cast<uint8_t*>(reinterpret_cast<void* (*)(void*)>(base + kSkeletonOf)(body));
    uint8_t probe[0x1E0];
    if (!pointer(skeleton) || !pMemRead(skeleton, probe, sizeof(probe))) return g_skeleton.store(nullptr), 50;
    static uint8_t* asked;
    static int askedBones;
    static ULONGLONG askedAt;
    const int bones = at<int32_t>(probe, kBody);
    if (skeleton != asked || bones != askedBones || now - askedAt > 5000) {
        int ids[2][3];
        for (int k = 0; k < 2; k++) for (int i = 0; i < 3; i++) ids[k][i] = pedBone(me, kArmTags[k][i]);
        if (skeleton != asked)
            log("his arms' bones: %d %d %d and %d %d %d of %d", ids[0][0], ids[0][1], ids[0][2], ids[1][0], ids[1][1], ids[1][2], bones);
        asked = skeleton, askedBones = bones, askedAt = now;
        Lock l(g_wordLock);
        memcpy(g_arms, ids, sizeof(g_arms));
    }
    g_skeleton.store(skeleton, std::memory_order_release);
    return 50;
}

void scriptMain() {
    pSubscribe(g_module, VS_EVENTS "state", onState, nullptr);
    pSubscribe(g_module, VS_EVENTS "hello", onHello, nullptr);
    log("loaded (%s)", MG_VERSION_STR);
    sayPlugin();
    for (;;) pWait(scriptTick(GetTickCount64()));
}

bool resolve() {
    HMODULE vh = GetModuleHandleW(L"ViceHook.dll");
    if (!vh) return false;
    auto get = [&](const char* n) { return reinterpret_cast<void*>(GetProcAddress(vh, n)); };
    pLog = reinterpret_cast<LogLineFn>(get("logLine"));
    // (a module's second script has a call of its own)
    pScriptRegister = reinterpret_cast<ScriptRegisterFn>(get("scriptRegisterAdditionalThread"));
    if (!pScriptRegister) pScriptRegister = reinterpret_cast<ScriptRegisterFn>(get("scriptRegister"));
    pScriptUnregister = reinterpret_cast<ScriptUnregisterFn>(get("scriptUnregister"));
    pWait = reinterpret_cast<ScriptWaitFn>(get("scriptWait"));
    pInit = reinterpret_cast<NativeInitFn>(get("nativeInit"));
    pPush = reinterpret_cast<NativePushFn>(get("nativePush64"));
    pCall = reinterpret_cast<NativeCallFn>(get("nativeCall"));
    pSubscribe = reinterpret_cast<EventSubscribeFn>(get("eventSubscribe"));
    pEmit = reinterpret_cast<EventEmitFn>(get("eventEmit"));
    pGameBase = reinterpret_cast<GameBaseFn>(get("getGameBase"));
    pMemRead = reinterpret_cast<MemReadFn>(get("memRead"));
    pGameVersion = reinterpret_cast<GameVersionFn>(get("getGameVersion"));
    pGameBuildName = reinterpret_cast<GameBuildNameFn>(get("getGameBuildName"));
    pHookInstall = reinterpret_cast<HookInstallFn>(get("hookInstall"));
    pHookRemove = reinterpret_cast<HookRemoveFn>(get("hookRemove"));
    if (!pScriptRegister || !pWait || !pInit || !pPush || !pCall || !pSubscribe || !pEmit) {
        log("this ViceHook.dll lacks what it needs (0.24.0 or newer): not started");
        return false;
    }
    return true;
}

}  // namespace

bool viceSteerAttach(HMODULE module) {
    g_module = module;
    if (!resolve()) return false;
    pScriptRegister(module, scriptMain);
    return true;
}

void viceSteerDetach() {
    letGo();
    if (pHookRemove) for (int* id : {&g_handsHook, &g_wheelHook}) if (*id) pHookRemove(*id), *id = 0;
    if (pScriptUnregister) pScriptUnregister(g_module);
}
