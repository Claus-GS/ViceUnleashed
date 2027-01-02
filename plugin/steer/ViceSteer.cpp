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
//              while the game itself has that hand on the rim, or lying about: one it moves to the window or the radio is
//              the game's. When he shifts, the hand on the gear lever's side goes to it and comes back.
//
// Nothing is in the game until the player first drives a car with this switched on. From then on it is one look at a
// number for each car's wheel and each body the game poses, and some microseconds for the player's own.
// What is known of the game's code is others' work; the code is ours. NOTICE.md names them.
//
// Messages on ViceHook's event bus:
//   Lua -> plugin  VS_EVENTS "state"   {"on": 1 = he drives a car and the wheel is wanted, "hands": 1 = the hands too,
//                                       "lock": degrees from lock to lock, and steerfx::Tune's numbers by the names in
//                                       onState; "shift": a number that is another one with every shift of his, 0: none
//                                       yet, "was", "gear": the gears, -1 reverse, 0 neutral}: five times a second while
//                                       he drives, and as anything changes
//                  VS_EVENTS "hello"   {}: asks for the next message
//   plugin -> Lua  VS_EVENTS "plugin"  {"build", "wheel": "" = it works, else why not, "hands": the same, "arms": which
//                                       make of hands it has (2: the ones of 0.5.0)}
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
bool boneAt(Ent e, int bone, Vec& v) {
    pInit(0xCB97E35A7D305AF1ull);  // ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE
    pPush(e.a), pPush(e.b), pPush(static_cast<uint32_t>(bone));
    return vectorOf(pCall(), v);
}
bool placeOf(Ent e, Vec& v) {
    pInit(0x6C660BB25792A0F9ull);  // ENTITY::GET_ENTITY_COORDS
    pPush(e.a), pPush(e.b), pPush(1);
    return vectorOf(pCall(), v);
}
bool boneTurn(Ent car, int bone, Vec& v) {
    pInit(0x8D09B8C0C54C5889ull);  // how a bone is turned in the world, radians, in the order 2
    pPush(car.a), pPush(car.b), pPush(static_cast<uint32_t>(bone)), pPush(0), pPush(2);
    return vectorOf(pCall(), v);
}

// Where a bone is in its entity's skeleton, which has metres of its own
bool boneIn(Ent e, int bone, Vec& v) {
    pInit(0x7F9A6E15A1DEBEEDull);  // ENTITY::VI_GET_LOCAL_POSITION_OF_ENTITY_BONE
    pPush(e.a), pPush(e.b), pPush(static_cast<uint32_t>(bone));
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
    bool hide = false;  // his arms aren't to be seen: the camera is at his eyes
    bool both = true;  // under way he drives with both hands: one that lies about comes to the wheel
    float lead = 1;  // the hands go by where the wheel will be drawn (0: by where it was)
    float size = 0;  // how big he is drawn, when the mod says it (0: as it is measured)
    double shift = 0;  // his last shift
    int was = 0, gear = 0;
    steerfx::Tune tune;
};
Said g_said;
steerfx::Motion g_motion;  // (with g_said's lock)
std::atomic<ULONGLONG> g_saidAt{0};
steerfx::Wheel g_wheel;  // where it is, in the driver's axes, metres of the world
float g_aside = 0.37f;   // and the car's middle: so far to his right, less than 0: to his left
int g_wheelKnown = 0;    // another number for each car's; 0: not known
float g_size = 1;        // and how big he is drawn: 1 as his skeleton is (the game draws Lucia at 0.942)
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
// Of it, for the hands: the angle, its speed, when, how long a turn lasts, and where it is bound
struct Turned {
    float at = 0, speed = 0, every = 0, slid = 0;
    double when = -1;
    steerfx::Bound bound;
};
Turned g_turned;
std::atomic_flag g_turnedLock = ATOMIC_FLAG_INIT, g_rimBusy = ATOMIC_FLAG_INIT;
std::atomic<uint32_t> g_rimCalls{0};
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
        g_turned = {to, g_rim.speed, dt, g_rim.slid, now, steerfx::Bound(g_rim)};
    }
    g_rimCalls.fetch_add(1, std::memory_order_relaxed);
    if (std::fabs(game) > g_rimGame.load(std::memory_order_relaxed)) g_rimGame.store(std::fabs(game), std::memory_order_relaxed);
    if (std::fabs(to) > g_rimMost.load(std::memory_order_relaxed)) g_rimMost.store(std::fabs(to), std::memory_order_relaxed);
    g_rimOwn.store(g_rim.most, std::memory_order_relaxed);
    const float rate = std::fabs(g_rim.speed);
    if (rate > g_rimRate.load(std::memory_order_relaxed)) g_rimRate.store(rate, std::memory_order_relaxed);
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
    steerfx::Gauge gauge;
    struct Side {
        float held = 0, away = 0, share = 0;  // seconds the game's hand is on the rim, and off it
        bool on = false, wrote = false;
        float rests = 0, stirs = 0;  // seconds the game's hand lies still somewhere, where, and seconds it has left there
        Vec lies;
        bool fetched = false;  // and was taken from there to the wheel
        Place last;  // what was written for the hand: the game doesn't pose him afresh on every pass
        Place collar, his;  // and the game's own, from the last time it did
        bool told = false;
    } side[2];
    double when = -1;
    bool busy = false;  // the car goes, or the turn needs both hands
    float calm = 0;
    double shift = -1;  // the last shift of his that was seen
};
Driver g_driver;
std::atomic_flag g_driverBusy = ATOMIC_FLAG_INIT;
enum Odd : int { FINE, NO_WHEEL, NO_ARMS, LAYOUT, FAR_OFF, ODDS };
const char* const kOdd[ODDS] = {"", "this car's wheel isn't where a driver has one", "his arms' bones weren't found",
                                "his bones don't read as they should", "the wheel hasn't been turned by the mod"};
struct Tally {
    std::atomic<uint32_t> passes{0}, posed{0}, again{0}, taken{0}, slipped{0}, shifts{0}, odd[ODDS];
    std::atomic<int> last{FINE};
    std::atomic<double> cost{0};
    std::atomic<float> radius{0}, before{0}, shorts{0}, twist{0};  // m, and the furthest a forearm was twisted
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

bool findArms(const uint8_t* skeleton, const Bones& s, int body, const int ids[2][3], steerfx::Arm arm[2]) {
    const auto* data = at<uint8_t*>(skeleton, kData);
    const auto* parents = pointer(data) ? at<int16_t*>(data, kParents) : nullptr;
    const auto* cloth = at<uint16_t*>(skeleton, kClothParents);
    if (!pointer(parents)) return false;
    const auto parentOf = [&](int b) -> int {
        if (b < body) return parents[b];
        if (!pointer(cloth)) return -1;
        const uint16_t p = cloth[b - body];
        return p < s.n && p != b ? p : -1;
    };
    for (int k = 0; k < 2; k++) if (!arm[k].find(k, s.n, ids[k][0], ids[k][1], ids[k][2], parentOf)) return false;
    return true;
}

// In first person, if he wants it so: only the wheel is seen. It needs no wheel where the mod knows one, and no hands on it
struct Hidden {
    uint8_t* skeleton = nullptr;
    int bones = 0, ids[2][3] = {};
    bool usable = false, told = false;
    steerfx::Arm arm[2];
} g_hidden;
std::atomic_flag g_hiddenBusy = ATOMIC_FLAG_INIT;

void hideArms(uint8_t* skeleton) {
    int ids[2][3];
    {
        Lock l(g_wordLock);
        if (!g_said.on || !g_said.hide) return;
        memcpy(ids, g_arms, sizeof(ids));
    }
    if (!spoken() || g_hiddenBusy.test_and_set(std::memory_order_acquire)) return;
    struct Free { ~Free() { g_hiddenBusy.clear(std::memory_order_release); } } free_;
    const Bones s{at<uint8_t*>(skeleton, kBuffer), at<int32_t>(skeleton, kActive)};
    const int body = at<int32_t>(skeleton, kBody), all = at<int32_t>(skeleton, kAll);
    if (!pointer(s.at) || s.n < 20 || s.n > 4096 || body < 20 || body > all || all > 4096) return;
    Hidden& h = g_hidden;
    if (skeleton != h.skeleton || s.n != h.bones || memcmp(ids, h.ids, sizeof(ids)) != 0) {
        h.skeleton = skeleton, h.bones = s.n, memcpy(h.ids, ids, sizeof(ids));
        h.usable = findArms(skeleton, s, body, ids, h.arm);
    }
    bool done = h.usable;
    for (int k = 0; k < 2 && done; k++) done = h.arm[k].hide(s);
    if (!h.told) h.told = true, log("in first person his arms %s", done ? "are hidden" : "can't be hidden: their bones weren't found");
}

void driverPosed(uint8_t* skeleton) {
    if (g_driverBusy.test_and_set(std::memory_order_acquire)) return;
    struct Free { ~Free() { g_driverBusy.clear(std::memory_order_release); } } free_;
    const double now = seconds();
    Driver& d = g_driver;
    Said said;
    steerfx::Wheel wheel;
    steerfx::Motion motion;
    float size, aside;
    int known, ids[2][3];
    {
        Lock l(g_wordLock);
        said = g_said, wheel = g_wheel, aside = g_aside, known = g_wheelKnown, size = g_size, motion = g_motion;
        memcpy(ids, g_arms, sizeof(ids));
    }
    if (said.size > 0.5f) size = said.size;
    g_tally.passes.fetch_add(1, std::memory_order_relaxed);
    const Bones s{at<uint8_t*>(skeleton, kBuffer), at<int32_t>(skeleton, kActive)};
    const int body = at<int32_t>(skeleton, kBody), all = at<int32_t>(skeleton, kAll);
    if (!pointer(s.at) || s.n < 20 || s.n > 4096 || body < 20 || body > all || all > 4096) return odd(LAYOUT);
    if (!known) return odd(NO_WHEEL);
    if (skeleton != d.skeleton || s.n != d.bones || known != d.wheel) {
        d = Driver();
        d.skeleton = skeleton, d.bones = s.n, d.wheel = known;
        d.usable = findArms(skeleton, s, body, ids, d.arm);
    }
    if (!d.usable) return odd(NO_ARMS);
    const float dt = d.when < 0 ? 0.f : static_cast<float>(std::clamp(now - d.when, 0.0, 0.1));
    d.when = now;

    Turned rim;
    { Lock l(g_turnedLock); rim = g_turned; }
    const double age = now - rim.when;
    const bool turns = rim.when >= 0 && age < 0.5, live = said.on && said.hands && spoken() && turns;
    if (rim.when < 0) odd(FAR_OFF);
    // The body is posed before the car's wheel is turned, or after: where the wheel will be in this picture
    float turned = rim.at;
    if (said.lead > 0 && age > 0.7 * double(rim.every)) turned += rim.speed * std::min(rim.every, 0.05f) * said.lead;

    // From here on all is in his skeleton's own metres, which are longer than the world's when he is drawn smaller than it.
    // (The rim turns about its bone, so that is its middle.)
    const steerfx::Tune tune = said.tune.of(size);
    wheel.middle = wheel.middle * (1 / size) + wheel.up() * tune.up + wheel.right() * tune.right;

    // Under way he drives with both hands, and a hand that lies about is fetched
    const bool needs = std::fabs(rim.at) > 60 * kDeg || rim.slid > 0.4f;
    if (needs || (said.both && motion.speed() > 2)) d.busy = true, d.calm = 0;
    else if (std::fabs(rim.at) < 25 * kDeg && !(said.both && motion.speed() > 0.5f) && (d.calm += dt) > 2.5f) d.busy = false;

    bool on[2], fresh[2];
    for (int k = 0; k < 2; k++) {
        auto& side = d.side[k];
        steerfx::Arm& arm = d.arm[k];
        if (!reads(s, arm.upper, arm.collar)) return odd(LAYOUT);
        const Place hand = Bones::read(s.object(arm.hand));
        if (!steerfx::finite(hand.t)) return odd(LAYOUT);
        fresh[k] = !(side.wrote && memcmp(&hand, &side.last, sizeof(hand)) == 0) && !arm.hidden(s);
        if (fresh[k]) {
            side.his = hand, side.collar = Bones::read(s.object(arm.collar));
            // (the wheel far round, the game's own arm is wrung and its hand comes off it: it is still his to steer with)
            const bool far_ = std::fabs(rim.at) > 120 * kDeg && turns;
            const bool holds = wheel.holds(hand.t, !side.on ? 0.f : far_ ? 0.14f : 0.07f);
            side.held = holds ? side.held + dt : 0, side.away = holds ? 0 : side.away + dt;
            if (side.held > 0.12f) side.on = true;
            if (side.away > (far_ ? 0.4f : 0.12f)) side.on = false;
            // It lies still, and low: not at his ear, nor up at the roof. When the game moves it, it is the game's again (or it
            // is on its way to the wheel by itself, so that is waited for)
            if (steerfx::length(hand.t - side.lies) < (side.fetched ? 0.12f : 0.04f)) side.rests += dt, side.stirs = 0;
            else if (!side.fetched || (side.stirs += dt) > 0.4f) side.lies = hand.t, side.rests = side.stirs = 0;
            const bool low = hand.t.z < Bones::read(s.object(arm.upper)).t.z - 0.10f;
            side.fetched = d.busy && !side.on && side.rests > 0.5f && low;
            // How his arms are made, and how wide the rim is: from the game's own pose, while its arms aren't wrung
            if (turns && side.on && holds && (!arm.based || std::fabs(rim.at) < 45 * kDeg)) {
                arm.learn(s, arm.based ? 1 - std::exp(-dt / 0.2f) : 1);
                if (!arm.handy && arm.based) {
                    const bool found = arm.study([&](int i) { return arm.base[i]; });
                    if (!side.told) side.told = true, log("his %s hand: %s", k ? "right" : "left", found ? "its fingers are known" : "its fingers weren't found, so it stays the game's");
                }
            }
            if (turns && side.on && holds && arm.handy) {
                const Vec grip = arm.grip(s);
                d.gauge.see(wheel.out(grip) * size, wheel.before(grip) * size, dt);
            }
        } else {
            g_tally.again.fetch_add(1, std::memory_order_relaxed);
        }
        const bool want = live && (side.on || side.fetched) && arm.handy;
        side.share = std::clamp(side.share + (want ? dt : -dt) / 0.35f, 0.f, 1.f);
        on[k] = arm.handy && (want || side.share > 0);
    }
    steerfx::Ring ring = d.gauge.ring(wheel, said.tune, size);
    g_tally.radius.store(ring.radius * size, std::memory_order_relaxed), g_tally.before.store(ring.before * size, std::memory_order_relaxed);
    // He has shifted: the hand that sits at the car's middle goes to the lever there
    const int near_ = aside < -0.12f ? 0 : 1;
    if (said.shift != d.shift) {
        if (d.shift >= 0 && said.shift > 0 && live && on[near_]) d.hands.shift(near_, said.was, said.gear, tune), g_tally.shifts.fetch_add(1, std::memory_order_relaxed);
        d.shift = said.shift;
    }
    d.hands.rest(-tune.rest, tune.rest);
    const uint32_t took = d.hands.taken, slid = d.hands.slipped;
    d.hands.step(turned, dt, tune, on, rim.bound);
    g_tally.taken.fetch_add(d.hands.taken - took, std::memory_order_relaxed);
    g_tally.slipped.fetch_add(d.hands.slipped - slid, std::memory_order_relaxed);
    const float middle = tune.leverAside > 0 ? tune.leverAside : std::clamp(std::fabs(aside), 0.28f, 0.46f) / size;
    const Vec gate = d.hands.lever.at();
    ring.knob = {(near_ ? middle : -middle) + gate.x * tune.throws * 0.6f, wheel.middle.y + tune.leverAhead + gate.y * tune.throws,
                 wheel.middle.z - tune.leverDown};
    steerfx::Arm::Plan plan[2];
    for (int k = 0; k < 2; k++) {
        auto& side = d.side[k];
        const float share = steerfx::smooth(side.share);
        if (!on[k] || share <= 0) {
            side.wrote = false, d.arm[k].had = {};
            continue;
        }
        if (!fresh[k] && share < 1) continue;  // (half way between ours and the game's: and the game's isn't here)
        plan[k] = d.arm[k].plan(ring, d.hands.hand[k], d.hands.raise[k], tune, share, side.collar, side.his);
    }
    steerfx::Arm::apart(d.arm, plan, wheel.axis, d.hands.upper, dt);
    for (int k = 0; k < 2; k++) {
        auto& side = d.side[k];
        steerfx::Arm& arm = d.arm[k];
        if (!arm.put(s, plan[k], tune)) continue;
        side.wrote = true, side.last = Bones::read(s.object(arm.hand));
        g_tally.posed.fetch_add(1, std::memory_order_relaxed);
        if (plan[k].share < 1) continue;
        if (arm.shorts * size > g_tally.shorts.load(std::memory_order_relaxed)) g_tally.shorts.store(arm.shorts * size, std::memory_order_relaxed);
        if (std::fabs(arm.twisted) > std::fabs(g_tally.twist.load(std::memory_order_relaxed))) g_tally.twist.store(arm.twisted, std::memory_order_relaxed);
    }
    const double took_ = (seconds() - now) * 1e6, was = g_tally.cost.load(std::memory_order_relaxed);
    g_tally.cost.store(was + (took_ - was) * 0.02, std::memory_order_relaxed);
}

void hkPosePass(uint8_t* skeleton, void* frame, void* places, void* more) {
    reinterpret_cast<PosePassFn>(__atomic_load_n(&g_posePass, __ATOMIC_ACQUIRE))(skeleton, frame, places, more);
    if (skeleton && skeleton == g_skeleton.load(std::memory_order_acquire)) driverPosed(skeleton), hideArms(skeleton);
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
    snprintf(json, sizeof(json), "{\"build\":\"%s\",\"wheel\":\"%s\",\"hands\":\"%s\",\"arms\":2}", MG_VERSION_STR,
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
    w.on = field(json, "on", 0) > 0, w.hands = field(json, "hands", 0) > 0, w.hide = field(json, "hide", 0) > 0;
    w.lead = f("lead", 1, 0, 2), w.both = field(json, "both", 1) > 0;
    w.size = f("size", 0, 0, 2);
    w.shift = field(json, "shift", 0);
    w.was = static_cast<int>(std::clamp(field(json, "was", 0), -1.0, 12.0)), w.gear = static_cast<int>(std::clamp(field(json, "gear", 0), -1.0, 12.0));
    steerfx::Tune& t = w.tune;
    t.lock = f("lock", plain.lock * 2, 180, 1440, kDeg) / 2;
    t.calm = f("calm", plain.calm, 60, 3600, kDeg), t.brisk = std::max(t.calm, f("brisk", plain.brisk, 60, 3600, kDeg));
    t.slide = f("slide", plain.slide, 60, 3600, kDeg), t.back = f("back", plain.back, 60, 3600, kDeg);
    t.quickness = f("quickness", plain.quickness, 3, 40), t.grip = f("grip", plain.grip, 0, 1);
    t.steady = f("steady", plain.steady, 0, 40, kDeg), t.life = f("life", plain.life, 0, 10, kDeg);
    t.over = f("over", plain.over, 60, 260, kDeg), t.across = std::max(f("across", plain.across, 60, 260, kDeg), t.over);
    t.low = f("low", plain.low, 10, 100, kDeg), t.under = std::min(f("under", plain.under, -40, 90, kDeg), t.low);
    t.takeOver = std::min(f("take_over", plain.takeOver, 45, 200, kDeg), t.across);
    t.beyond = std::min(f("beyond", plain.beyond, 45, 200, kDeg), t.across);
    t.takeUnder = std::min(f("take_under", plain.takeUnder, -45, 60, kDeg), t.low);
    t.change = f("change", plain.change, 5, 1000, kDeg), t.cross = f("cross", plain.cross, 0, 1000, kDeg);
    t.high = f("high", plain.high, 0, 1000, kDeg), t.step = f("step", plain.step, 5, 180, kDeg);
    t.move = f("move", plain.move, 0.05, 1.5), t.quick = std::min(f("quick", plain.quick, 0.03, 1.5), t.move);
    t.lift = f("lift", plain.lift, 0, 0.2), t.settle = f("settle", plain.settle, 0.05, 10);
    t.rest = f("rest", plain.rest, 20, 110, kDeg);
    t.leverAhead = f("lever_ahead", plain.leverAhead, -0.4, 0.4), t.leverDown = f("lever_down", plain.leverDown, -0.3, 0.6);
    t.leverAside = f("lever_aside", 0, 0, 0.7), t.knob = f("lever_half", plain.knob, 0.008, 0.05);
    t.throws = f("lever_throw", plain.throws, 0, 0.1), t.fetch = f("lever_fetch", plain.fetch, 0.05, 1);
    t.push = f("lever_push", plain.push, 0.03, 1), t.stay = f("lever_stay", plain.stay, 0, 5), t.leave = f("lever_leave", plain.leave, 0.05, 1.5);
    t.radius = f("radius", plain.radius, 0, 0.3), t.tube = f("tube", plain.tube, 0.005, 0.04);
    if (t.radius < 0.1f) t.radius = 0;
    t.grasp = f("grasp", plain.grasp, 0.3, 1.5), t.round = f("round", plain.round, -40, 60, kDeg);
    t.slant = f("slant", plain.slant, 0, 60, kDeg);
    t.forward = f("forward", 0, -0.04, 0.04), t.off = f("off", 0, -0.02, 0.04);
    t.elbowRest = f("elbow_rest", plain.elbowRest, -20, 90, kDeg), t.elbow = f("elbow", plain.elbow, 0, 90, kDeg);
    t.up = f("up", 0, -0.15, 0.15), t.right = f("right", 0, -0.15, 0.15);
    t.out = f("out", 0, -0.1, 0.1), t.closer = f("closer", 0, -0.1, 0.1);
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

// How big he is drawn: his left thigh in the world, and in his skeleton. 0: no telling
float sizeOf(Ent ped) {
    const int from = pedBone(ped, tagOf("SKEL_L_THIGH")), to = pedBone(ped, tagOf("SKEL_L_CALF"));
    Vec a, b, c, d;
    if (from < 0 || to < 0 || !boneAt(ped, from, a) || !boneAt(ped, to, b) || !boneIn(ped, from, c) || !boneIn(ped, to, d)) return 0;
    const float world = length(b - a), own = length(d - c);
    return own > 0.1f && world > 0.6f * own && world < 1.6f * own ? world / own : 0;
}

// Where the car's wheel is, from its driver: looked at several times and the middle one of each number taken, as the car
// and its driver are moved one after the other. Standing nearly still is best, and looked for anew then.
struct Finder {
    static constexpr int kLooks = 7;
    Ent car{}, ped{};
    int bone = -1, n = 0;
    bool slow = false, done = false, said = false;
    float v[7][kLooks];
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
        Vec mid, turn, own;
        if (!frameOf(body, f) || !boneAt(c, bone, mid) || !boneTurn(c, bone, turn) || !placeOf(c, own)) return;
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
        const float s[7] = {mid.x, mid.y, mid.z, -ahead.x, -ahead.y, -ahead.z, f.in(own - f.at).x};
        for (int i = 0; i < 7; i++) v[i][n] = s[i];
        if (++n < kLooks) return;
        float m[7];
        for (int i = 0; i < 7; i++) std::nth_element(v[i], v[i] + kLooks / 2, v[i] + kLooks), m[i] = v[i][kLooks / 2];
        n = 0, done = true;
        steerfx::Wheel w{{m[0], m[1], m[2]}, steerfx::unit(Vec{m[3], m[4], m[5]})};
        const bool sane = w.sane();
        log("%s (%.2f, %.2f, %.2f) m from him, its column leaning %.0f degrees, the car's middle %.2f m to his right%s%s",
            slow ? "its middle is" : "on the move its middle is about", double(m[0]), double(m[1]), double(m[2]),
            double(std::asin(std::clamp(m[5], -1.f, 1.f)) / kDeg), double(m[6]),
            read ? "" : " (a guess)", sane ? "" : ": not where a driver's own wheel is, so the hands stay the game's");
        static int count;
        Lock l(g_wordLock);
        if (!sane) g_wheelKnown = 0;
        else if (g_wheel = w, g_aside = m[6]; !g_wheelKnown) g_wheelKnown = ++count;  // (the same car seen better: no fresh start)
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
    log("its quickest was %.0f degrees a second; the car did %.0f km/h at the most, and %s",
        double(g_rimRate.exchange(0) / kDeg), double(g_fastest.exchange(0) * 3.6f),
        g_sliding.exchange(0) > 0.4f ? "slid" : "didn't slide");
    const int last = t.last.exchange(FINE);
    log("the hands: %u passes, %u arms posed (%u on a pose of ours), taken anew %u times, slipped on %u, %u times to the gear lever; the rim is taken to be "
        "%.3f m from its middle and %.3f before it; an arm was %.3f m short at the most, a forearm twisted to %.0f degrees; "
        "%.1f us a pass%s%s",
        t.passes.exchange(0), p - posed, t.again.exchange(0), t.taken.exchange(0), t.slipped.exchange(0), t.shifts.exchange(0), double(t.radius.load()),
        double(t.before.load()), double(t.shorts.exchange(0)), double(t.twist.exchange(0) / kDeg), t.cost.load(),
        last ? "; not posed: " : "", kOdd[last]);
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
        const float size = sizeOf(me);
        static float told = -1;
        if (std::fabs(size - told) > 0.003f) {
            told = size;
            if (size > 0) log("he is drawn at %.1f%% of his skeleton's size", double(size * 100));
            else log("how big he is drawn isn't known: as big as his skeleton, then");
        }
        asked = skeleton, askedBones = bones, askedAt = now;
        Lock l(g_wordLock);
        memcpy(g_arms, ids, sizeof(g_arms));
        g_size = size > 0 ? size : 1;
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
