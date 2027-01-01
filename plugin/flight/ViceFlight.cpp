// ViceFlight.asi: the native half of the Vice Flight mod for GTA VI, for ViceHook 0.24.0 or newer (MIT licence).
//
// The Lua mod (scripts\vice-flight\main.lua) says when the player flies, what the picture is to be, and when he looks
// round. This plugin does what a Lua mod can't: on every frame the game draws it takes the game's own finished
// third-person camera and re-frames it (airfx.h), so nothing is a frame late and no second camera is drawn.
//
// Where: the game's camera manager hands its finished frame (place, axes, lens) to one function, which gives it to
// everything that draws. The manager's own call to it is led through this plugin first; the function itself isn't
// touched, so another mod's hook on it works as before, after this one. The frame is the manager's own copy, made afresh
// on every drawn frame, so nothing adds up, and with nothing to change nothing is written. Only a frame that is the
// gameplay camera's is changed: a cutscene, a cinematic camera, another mod's camera is left alone.
//
// What it costs: nothing is in the game until the player first flies. From then on the hook is one flag looked at per
// call until he flies again. Flying, a few microseconds a frame; the log says how many after each flight.
//
// Nothing here is shared with ViceUnleashed, Vice Shift or Vice Wheelie: no code they patch, no button they filter, no
// event they send but one that is only listened to: "viceunleashed:chase", or "viceshift:chase" from Vice Shift by
// itself. While that mod places its drift camera, this one stands aside.
//
// Messages on ViceHook's event bus (angles in degrees, lengths in metres, times in seconds):
//   Lua -> plugin  "viceflight:state"  {"kind": 1 a helicopter, 2 a plane, 0 not flying, "on": 1 = the camera wanted,
//                                       "look": 1 = the player looks round, "high": over the ground (under 0: not
//                                       known), "first": 1 = the game's first person wanted, "say": 1 = tell how it goes},
//                                       ten times a second
//                                       while he flies. When it stops, the game's own camera is back within a second or so.
//   Lua -> plugin  "viceflight:set"    {"kind": 1 or 2, the names in onSet below}: the picture for that kind.
//   Lua -> plugin  "viceflight:hello"  {} : asks for the next message.
//   plugin -> Lua  "viceflight:plugin" {"version": 1, "build": "0.3.0"}
//   plugin -> Lua  "viceflight:flying" twice a second while "say" is on: {"ok": true, "frames", "placed", "share",
//                                       "low", "fast", "speed", "us", "most", "why"} or {"ok": false, "why": "..."}
//   plugin -> Lua  "viceflight:landed" the flight in numbers, once it is over
//   plugin -> Lua  "viceflight:left"   {} : the first person asked for was left some other way (the game's own button)
//
// Inside a bigger mod's plugin (ViceFlight.h) its build may name these two: the DLL, for the log, and what the messages
// begin with, so that a separate Vice Flight that is still there isn't spoken to.
#ifndef VF_PLUGIN
#define VF_PLUGIN "ViceFlight.asi"
#endif
#ifndef VF_EVENTS
#define VF_EVENTS "viceflight:"
#endif
// (and what the log calls it: a mod without an air camera has this file for the glide between its views)
#ifndef VF_WHAT
#define VF_WHAT "the air camera"
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#ifdef _WIN32
#include <psapi.h>  // (for the shape of PSAPI_WORKING_SET_EX_INFORMATION alone: nothing of psapi.dll is used)
#endif

#include <atomic>
#include <cmath>
#include <cstdarg>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <initializer_list>

#include "ViceFlight.h"
#include "airfx.h"
#include "../glidefx.h"
#include "../roomfx.h"
#include "version.h"

namespace {

using airfx::kDeg;
using airfx::Vec;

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
using UnloadHandlerRegisterFn = void (*)(HMODULE, void (*)());
using HookVersionFn = uint32_t (*)();
using GameBaseFn = void* (*)();
using MemReadFn = BOOL (*)(const void*, void*, size_t);
using MemWriteFn = BOOL (*)(void*, const void*, size_t);
using GameVersionFn = uint32_t (*)();
using GameBuildNameFn = int (*)(char*, int);
struct Vector3 { float x, y, z, w; };
struct RayHit { Vector3 pos, normal; Ent entity; };  // ViceHook's VhRayHit
static_assert(sizeof(RayHit) == 48, "as ViceHook has it");
using RaycastFn = int (*)(const Vector3*, const Vector3*, int, Ent, int, RayHit*);

ScriptRegisterFn pScriptRegister;
ScriptUnregisterFn pScriptUnregister;
ScriptWaitFn pWait;
NativeInitFn pInit;
NativePushFn pPush;
NativeCallFn pCall;
EventSubscribeFn pSubscribe;
EventEmitFn pEmit;
LogLineFn pLog;
UnloadHandlerRegisterFn pUnloadHandlerRegister;
HookVersionFn pHookVersion;
GameBaseFn pGameBase;
MemReadFn pMemRead;
MemWriteFn pMemWrite;
GameVersionFn pGameVersion;
GameBuildNameFn pGameBuildName;
RaycastFn pRaycast;  // (since ViceHook 0.32.0; null: the air camera doesn't look for walls)

HMODULE g_module;
constexpr int kProtocol = 1;  // the version in "viceflight:plugin"

void log(const char* fmt, ...) {
    if (!pLog) return;
    char line[1024] = VF_PLUGIN ": ";
    const size_t n = strlen(line);
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(line + n, sizeof(line) - n, fmt, ap);
    va_end(ap);
    pLog(line);
}

// ---- the game's memory, read on every frame -------------------------------------------------------------------------
// As Vice Shift does it, for the reason found there: ViceHook's guarded read asks Windows about the pages on every call,
// which can take up to a millisecond where the game keeps its things. So Windows is asked the quick way first (are these
// one or two pages in the working set and readable: K32QueryWorkingSetEx, under a microsecond), and the block is copied
// as it is. No, or not known: ViceHook's guarded read, and its yes stands for that place and those pages for kPeekMs.
constexpr ULONGLONG kPeekMs = 2000, kPeekApart = 170;
struct Peek {  // one place in this code that reads; one thread at a time
    uintptr_t first = 0, last = 0;  // the pages found readable
    ULONGLONG at = 0;               // and when
};

inline int64_t perfNow() {
    LARGE_INTEGER t;
    QueryPerformanceCounter(&t);
    return t.QuadPart;
}
double perfUs() {  // microseconds in a tick of that timer
    static double us = 0;
    LARGE_INTEGER f;
    if (!(us > 0) && QueryPerformanceFrequency(&f) && f.QuadPart > 0) us = 1e6 / double(f.QuadPart);
    return us;
}

using PagesFn = BOOL(WINAPI*)(HANDLE, PVOID, DWORD);  // from kernel32 by name (Windows 7 on)
PagesFn pPages;
constexpr DWORD kReadable = PAGE_READONLY | PAGE_READWRITE | PAGE_WRITECOPY | PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE |
                            PAGE_EXECUTE_WRITECOPY;
bool pagesThere(uintptr_t first, uintptr_t last) {
    if (!pPages || last - first > 1) return false;
    PSAPI_WORKING_SET_EX_INFORMATION ws[2];
    memset(ws, 0, sizeof(ws));
    const DWORD count = static_cast<DWORD>(last - first + 1);
    for (DWORD i = 0; i < count; i++) ws[i].VirtualAddress = reinterpret_cast<void*>((first + i) << 12);
    if (!pPages(GetCurrentProcess(), ws, count * static_cast<DWORD>(sizeof(ws[0])))) return false;
    for (DWORD i = 0; i < count; i++) {
        const auto& v = ws[i].VirtualAttributes;
        const DWORD protection = static_cast<DWORD>(v.Win32Protection);
        if (!v.Valid || v.LargePage || v.Bad || !(protection & kReadable) || (protection & (PAGE_GUARD | PAGE_NOACCESS)))
            return false;
    }
    return true;
}
bool peek(Peek& k, const void* from, void* out, size_t n) {
    const auto a = reinterpret_cast<uintptr_t>(from);
    if (a < 0x10000 || !n || a + n < a) return false;
    const uintptr_t first = a >> 12, last = (a + n - 1) >> 12;
    const ULONGLONG now = GetTickCount64();
    // (each place asks the long way at its own pace, so that no frame waits for several of them)
    const ULONGLONG every = kPeekMs + kPeekApart * ((reinterpret_cast<uintptr_t>(&k) / sizeof(Peek)) % 8);
    if ((first == k.first && last == k.last && now - k.at < every) || pagesThere(first, last)) {
        memcpy(out, from, n);
        return true;
    }
    const bool ok = pMemRead(from, out, n);
    if (ok) k.first = first, k.last = last, k.at = now;
    else k = Peek{};
    return ok;
}

// ---- natives, by the ids in ViceHook's natives.h. Script thread only.

Ent playerPed() {
    pInit(0x6471F11FF69D8A77ull);  // PLAYER::PLAYER_PED_ID
    const uint64_t* r = pCall();
    return Ent{r[0], r[1]};
}
Ent vehicleOf(Ent ped) {
    pInit(0xE5D157829F6B52FEull);  // PED::GET_VEHICLE_PED_IS_USING
    pPush(ped.a), pPush(ped.b), pPush(0);
    const uint64_t* r = pCall();
    return Ent{r[0], r[1]};
}
Ent driverOf(Ent craft) {
    pInit(0x8F49AC9944BF22DDull);  // VEHICLE::GET_PED_IN_VEHICLE_SEAT, seat -1
    pPush(craft.a), pPush(craft.b), pPush(0xFFFFFFFFull);
    const uint64_t* r = pCall();
    return Ent{r[0], r[1]};
}
// Where a ped's head is, in the world's metres. False when the game doesn't say.
bool headOf(Ent ped, Vec& at) {
    pInit(0xBF1794B1E83F8039ull);  // PED::GET_PED_BONE_COORDS: the head (SKEL_HEAD), and nothing on top (a vector: two cells)
    pPush(ped.a), pPush(ped.b), pPush(21030), pPush(0), pPush(0);
    const uint64_t* r = pCall();
    float v[4] = {0, 0, 0, 0};
    if (!r) return false;
    memcpy(v, r, sizeof(v));
    at = {v[0], v[1], v[2]};
    return std::isfinite(v[0]) && std::isfinite(v[1]) && std::isfinite(v[2]) && (v[0] != 0 || v[1] != 0 || v[2] != 0);
}

// ---- the game, build 1.0.2.1 ----------------------------------------------------------------------------------------
// The facts (where the hand-off is, a frame's fields, the director) are Low Cam's by honker, albert7971's first-person
// mod's, fp-drivecam's and ViceHook's own; the code here is ours. docs/HOW-IT-WORKS.md names what comes from where.
constexpr uint32_t kBuildStamp = 1794606036u;  // the executable's PE timestamp: Xbox Series 1.0.2.1
constexpr uintptr_t kImageSize = 0x0B06D000;
constexpr uintptr_t kHandOff = 0x00F51CB0;     // the function the finished frame goes to, the frame in rcx
const uint8_t kHandOffHead[9] = {0x56, 0x57, 0x48, 0x81, 0xEC, 0xF8, 0x00, 0x00, 0x00};
constexpr uintptr_t kManagerCall = 0x00C6CB20;  // the camera manager's call to it, and what leads up to the call:
const uint8_t kManagerLead[8] = {0x48, 0x8D, 0x8C, 0x24, 0xD0, 0x01, 0x00, 0x00};  // lea rcx, [rsp+1D0h]: its own copy
constexpr uintptr_t kDirector = 0x099FECE8;    // a pointer to the gameplay director; the frame it made at +0x180
constexpr size_t kDirectorFrame = 0x180;
constexpr size_t kLens = 0x50;                 // in a frame, after the pose: the field of view, degrees
constexpr size_t kBody = 0x40;                 // in a CVehicle: its pose
constexpr uintptr_t kGuidToVehicle = 0x004372D0;
constexpr uintptr_t kViewState = 0x05047900, kViewStateVtable = 0x065B7D70;
constexpr size_t kViewMode = 0x98, kViewRequest = 0xA8;  // int32: 0 third person, 2 first person, -1 none
constexpr uintptr_t kGameMs = 0x0ABBEF40, kGameStep = 0x0ABBEF4C;  // the game's timer, and this frame's length on it (s)

#define VF_MS_ABI __attribute__((ms_abi))  // (the game's calling convention; the tests run this on Linux)
using GuidToVehicleFn = void* (*)(const Ent*);

struct Packed {  // a place as the game keeps it: metres inside a 32 m square, and which square
    float x, y, z;
    int16_t sx, sy;
};
struct Axis {
    float x, y, z, pad;
    Vec vec() const { return {x, y, z}; }
    void set(Vec v) { x = v.x, y = v.y, z = v.z; }
};
struct Pose {  // the same in a frame (+0) and in a vehicle (+0x40)
    Axis right, forward, up;
    Packed at;
};
static_assert(sizeof(Pose) == 0x40, "three axes and a packed place");

bool sound(const Pose& p) {
    for (const Axis* a : {&p.right, &p.forward, &p.up}) {
        const float n = airfx::dot(a->vec(), a->vec());
        if (!(n > 0.8f && n < 1.2f)) return false;  // (not a number fails too)
    }
    return std::fabs(airfx::dot(p.right.vec(), p.forward.vec())) < 0.05f && std::isfinite(p.at.x) &&
           std::isfinite(p.at.y) && std::isfinite(p.at.z);
}
// Moves a place by D metres. The square changes only when the place leaves it.
Packed moved(Packed p, Vec d) {
    const auto along = [](float& v, int16_t& square, float by) {
        const bool inside = v >= 0;
        v += by;
        while (v >= 32) v -= 32, square++;
        while (v < (inside ? 0 : -32)) v += 32, square--;
    };
    along(p.x, p.sx, d.x), along(p.y, p.sy, d.y);
    p.z += d.z;
    return p;
}
// From one place to another, metres.
Vec between(const Packed& from, const Packed& to) {
    return {to.x - from.x + 32.f * float(to.sx - from.sx), to.y - from.y + 32.f * float(to.sy - from.sy), to.z - from.z};
}

// In the world's own metres, as the natives have them.
Vec world(const Packed& p) { return {p.x + 32.f * float(p.sx), p.y + 32.f * float(p.sy), p.z}; }

// ---- the mod's word: written on the script thread, read on the game's camera thread --------------------------------

constexpr uint32_t kStaleMs = 500;  // of the game's time: a word older than this no longer counts
struct Word {
    int kind = 0;  // 1 a helicopter, 2 a plane
    bool on = false, looking = false, stunt = false;
    float height = -1;
    uint32_t ms = 0, count = 0;  // the game's time when it came; which one it is
    airfx::Settings set;
};
Word g_word;
airfx::Settings g_set[2] = {airfx::helicopter(), airfx::plane()};  // (script thread)
std::atomic_flag g_wordLock = ATOMIC_FLAG_INIT, g_busy = ATOMIC_FLAG_INIT;
Word word() {
    while (g_wordLock.test_and_set(std::memory_order_acquire)) {}
    const Word w = g_word;
    g_wordLock.clear(std::memory_order_release);
    return w;
}

std::atomic<ULONGLONG> g_stateAt{0}, g_driftAt{0};  // when the mod last spoke; when a drift camera was last up
std::atomic<uint8_t*> g_craft{nullptr};             // the CVehicle the player flies, from the script thread
std::atomic<ULONGLONG> g_craftAt{0};                // when that was last looked up
std::atomic<bool> g_first{false};                   // the game is in first person
// Each flight begins with the game's own camera. His log, Jan 1, 4:03 AM: with the game's own camera picked, and first
// person two seconds later at the most, the air camera came up whole for the three frames before first person was there:
// the picture hopped back 5 m. It was the flight before's. So each one is counted, and has the air camera begin anew;
// and one that begins on the way into first person doesn't bring it up at all, unless first person never comes.
std::atomic<uint32_t> g_flights{0};
std::atomic<bool> g_wantFirst{false};               // the mod wants first person
std::atomic<ULONGLONG> g_airWaits{0};               // and until then the air camera doesn't come up on the way there
std::atomic<bool> g_fed{false};                     // our camera came back in as the game's own: not again this flight
constexpr ULONGLONG kVouchMs = 200;                 // looked up no longer ago than this: it is there

// Why a frame was left as the game made it. The words are in kWhy; the numbers are the tally's.
enum Why : int { PLACED, OFF, NO_CRAFT, NOT_SHOWN, FIRST_PERSON, BEHIND_IT_NOT, DRIFT_CAM, UNSOUND, FED, OTHER_CALL, WHYS };
const char* const kWhy[WHYS] = {"placed", "camera off", "no aircraft", "another camera shows", "first person",
                                "the camera isn't behind the aircraft", "the drift camera is on", "unreadable",
                                "stood down", "another caller"};

struct Tally {  // one flight in numbers
    std::atomic<uint32_t> frames{0}, by[WHYS]{};
    std::atomic<int64_t> ticks{0}, most{0};
    std::atomic<uint32_t> slow{0};  // frames over 50 microseconds
    void clear() {
        frames = 0, ticks = 0, most = 0, slow = 0;
        for (auto& b : by) b = 0;
    }
} g_tally;
std::atomic<float> g_share{0.f}, g_low{0.f}, g_fast{0.f}, g_speed{0.f};  // for the menu
std::atomic<int> g_lastWhy{OFF};

// ---- on every drawn frame ------------------------------------------------------------------------------------------

// The air camera keeps out of the world (roomfx.h; his word, Dec 30: "implement something so the camera doesn't clip
// with the objects around the world"). The game's own camera does, and this one goes further out than that one has
// room for (a helicopter's 1.2 times as far) and sits at another angle. The arm is from the aircraft to the camera's
// place: this thread says it on every frame (g_airRig), the script's looks along it with the game's rays (airLook) and
// says what is free (g_airRoom), and the camera comes in along the same line: the aircraft stays where it is in the
// picture. A mast or a crane's arm is looked past; nothing is looked for beside the camera.
constexpr roomfx::Sizes kAirRoom{0.6f, 0.f, 1.f, 0.12f};
constexpr float kArmLeast = 4.4f;  // metres from the aircraft's middle: no nearer, whatever is in the way
roomfx::Tune g_airTune{kAirRoom};  // (those, and how fast it comes in and goes out, unless the mod says others)
std::atomic<bool> g_airWalls{false};  // the mod wants it (viceRoomSet)
roomfx::Rig g_airRig;
roomfx::Room g_airRoom;
std::atomic_flag g_airRigLock = ATOMIC_FLAG_INIT, g_airRoomLock = ATOMIC_FLAG_INIT;
std::atomic<uint32_t> g_airIn{0};     // for the log: frames with the camera in
std::atomic<float> g_airLeast{1.f};   // and the least of its arm it had
roomfx::Room airRoom() {
    while (g_airRoomLock.test_and_set(std::memory_order_acquire)) {}
    const roomfx::Room r = g_airRoom;
    g_airRoomLock.clear(std::memory_order_release);
    return r;
}

struct Flyer {  // the game's camera thread's own (g_busy)
    airfx::Rule rule;
    uint8_t* craft = nullptr;
    Packed was{};
    uint32_t ms = 0, wordCount = 0, flight = 0;
    float gap = 0, ground = 0;
    bool live = false, ground_ = false;
    Peek atCraft, atDirector;
    roomfx::Fit fit;  // the camera brought in for what is in its way
    uint32_t rigs = 0;
    void stop() {
        // (what the script found so far was for where the camera was until now: the next look is waited for)
        rule.reset(), fit.reset(airRoom().count), craft = nullptr, live = ground_ = false;
        g_share.store(0.f, std::memory_order_relaxed);
    }
} g_flyer;

// FRAME is the camera manager's own copy of the finished frame, on its stack: there and writable for the whole call.
Why placeCamera(uint8_t* frame, uintptr_t from) {
    Flyer& k = g_flyer;
    auto* base = static_cast<uint8_t*>(pGameBase());
    // The manager's call alone. (A caller outside the game's image is another mod that led the same call through itself
    // after us and passes the frame on; whether it is still the gameplay camera's is seen below.)
    const uintptr_t at = from - reinterpret_cast<uintptr_t>(base);
    if (at != kManagerCall + 5 && at < kImageSize) return OTHER_CALL;
    uint8_t* const craft = g_craft.load(std::memory_order_acquire);
    const uint32_t flight = g_flights.load(std::memory_order_relaxed);
    if (craft != k.craft || flight != k.flight) k.stop(), k.craft = craft, k.flight = flight, k.atCraft = Peek{};
    const Word w = word();
    uint32_t ms;
    float step, lens;
    memcpy(&ms, base + kGameMs, 4), memcpy(&step, base + kGameStep, 4);

    Pose game, body, shown;
    memcpy(&game, frame, sizeof(game)), memcpy(&lens, frame + kLens, 4);
    if (GetTickCount64() - g_craftAt.load(std::memory_order_relaxed) > kVouchMs) k.atCraft = Peek{};
    if (!sound(game) || !peek(k.atCraft, craft + kBody, &body, sizeof(body)) || !sound(body)) return k.stop(), UNSOUND;

    // Is this the gameplay camera's frame? Then it is where the director's own is. Another camera coming in is a frame
    // that leaves it bit by bit, and ours goes with it, eased; a cut is a jump, and ends ours at once.
    uint64_t director = 0;
    memcpy(&director, base + kDirector, 8);  // (a cell of the game's own image, read when the hook went in)
    const bool there = peek(k.atDirector, reinterpret_cast<uint8_t*>(director) + kDirectorFrame, &shown, sizeof(shown));
    const Vec gapV = there ? between(shown.at, game.at) : Vec{999, 0, 0};
    const float gap = std::min(airfx::length(gapV), 9999.f);
    const bool gameplay = gap < (k.live ? 0.5f : 0.25f);  // (a shake may be put on top of the director's own)
    if (k.live && !(std::fabs(gap - k.gap) < 2)) k.stop(), k.craft = craft;  // a cut
    k.gap = gap;

    airfx::Frame f;
    f.right = game.right.vec(), f.forward = game.forward.vec(), f.up = game.up.vec(), f.lens = lens;
    f.to = between(game.at, body.at);
    f.aRight = body.right.vec(), f.aForward = body.forward.vec();
    const float dist = airfx::length(f.to), ahead = airfx::dot(f.to, f.forward);
    const bool inside = !(ahead > 2.5f);                                  // (a cockpit's or a nose's camera, or one ahead)
    const bool behind = !inside && dist < 250 && ahead > dist * 0.766f;  // (within 40 degrees of the middle)
    const bool first = g_first.load(std::memory_order_relaxed);

    Why why = PLACED;
    if (g_fed.load(std::memory_order_relaxed)) why = FED;
    else if (!w.on || ms - w.ms > kStaleMs) why = OFF;
    else if (first) why = FIRST_PERSON;
    else if (!gameplay) why = NOT_SHOWN;
    else if (!behind) why = BEHIND_IT_NOT;
    else if (GetTickCount64() - g_driftAt.load(std::memory_order_relaxed) < 1000) why = DRIFT_CAM;
    else if (!(k.rule.weight() > 0) && g_wantFirst.load(std::memory_order_relaxed) &&
             GetTickCount64() < g_airWaits.load(std::memory_order_relaxed)) why = FIRST_PERSON;
    if (k.live && (first || inside)) k.stop(), k.craft = craft;

    // the time since the last frame: the game's own step, or its timer when a frame was missed in between
    const uint32_t passed = k.live ? ms - k.ms : 0;
    if (k.live && passed > 2000) k.stop(), k.craft = craft;
    if (k.live && passed) {
        f.dt = std::isfinite(step) && step >= 0.0005f && step <= 0.25f ? step : float(passed) * 0.001f;
        if (float(passed) > f.dt * 1500.f + 1.5f) f.dt = float(passed) * 0.001f;
        f.moved = between(k.was, body.at);
    }
    k.ms = ms, k.was = body.at, k.live = true;
    // The height over the ground comes ten times a second: what is kept is the ground's own, so that it goes on
    // between two of them.
    if (w.count != k.wordCount) k.wordCount = w.count, k.ground_ = w.height >= 0, k.ground = body.at.z - w.height;
    f.height = k.ground_ ? std::max(body.at.z - k.ground, 0.f) : -1.f;
    f.looking = w.looking, f.stunt = w.stunt, f.wanted = why == PLACED;

    const airfx::Shot o = k.rule.step(f, w.set);
    if (k.rule.fed()) g_fed.store(true, std::memory_order_relaxed);
    // The world in the way (roomfx.h). With nothing in it, TO is the rule's own.
    Vec to = o.to;
    const bool walls = g_airWalls.load(std::memory_order_relaxed);
    k.fit.step(airRoom(), f.dt, walls && o.changed, g_airTune.pace());
    if (o.changed && (walls || !k.fit.whole())) {
        roomfx::Rig g;
        g.place = {-o.to.x, -o.to.y, -o.to.z};
        const float flat = std::hypot(o.forward.x, o.forward.y);
        if (flat > 0.1f) g.right = {o.forward.y / flat, -o.forward.x / flat, 0};
        g.arm = k.fit.arm(), g.count = ++k.rigs;
        if (walls) {
            while (g_airRigLock.test_and_set(std::memory_order_acquire)) {}
            g_airRig = g;
            g_airRigLock.clear(std::memory_order_release);
        }
        if (!k.fit.whole()) {
            // (never into the aircraft itself: with a crate right behind it the camera was at a hundredth of its arm)
            to = o.to * std::max(k.fit.arm(), std::min(kArmLeast / std::max(airfx::length(o.to), 0.1f), 1.f));
            g_airIn.fetch_add(1, std::memory_order_relaxed);
            if (k.fit.arm() < g_airLeast.load(std::memory_order_relaxed))
                g_airLeast.store(k.fit.arm(), std::memory_order_relaxed);
        }
    }
    bool wrote = false;
    if (o.changed) {
        Pose out = game;
        out.right.set(o.right), out.forward.set(o.forward), out.up.set(o.up);
        out.at = moved(game.at, f.to - to);
        if (sound(out) && std::isfinite(o.lens)) {
            memcpy(frame, &out, sizeof(out));
            if (o.lens != lens) memcpy(frame + kLens, &o.lens, 4);
            wrote = true;
        }
    }
    g_share.store(k.rule.weight(), std::memory_order_relaxed), g_low.store(k.rule.low(), std::memory_order_relaxed);
    g_fast.store(k.rule.fast(), std::memory_order_relaxed), g_speed.store(k.rule.speed(), std::memory_order_relaxed);
    return o.changed && !wrote ? UNSOUND : why;
}

// ---- the glide between views (glidefx.h) ---------------------------------------------------------------------------
// His word, Dec 30: "do the smooth switching on all of them. Any camera that we've worked on." Every view of this
// plugin's ends up in the frame that is handed on here: the drift camera, the in-car views (seat, hood, bumper, bow),
// the air camera, the game's own. So this is where a change of view is glided over, for all of them at once and as
// the last thing done to the frame: where the mod itself changes the view (ALLOW, said by the script that does it:
// first person asked for or given back, another in-car view picked, the drift or the air camera let go as he gets
// out), the picture goes on from where it was and closes in on the new view. A cut of the game's own stays one.
// Nothing here knows which view is which: it sees the finished frame jump, and has the mod's word that it may.
//
// And the way into first person (LEAD): before the game is asked for it, the picture sets off for the driver's eyes
// in the view it still has, and this thread says when the game is to be asked.
//
// What it costs: while he drives (and for two seconds after) the frame's place is read and compared, well under a
// microsecond; a frame is written only while a glide is under way. With the glide's length at 0 it is not looked at.
constexpr float kEyesUp = 0.045f;    // the game's first-person camera sits this far over the head's bone (his log, on foot)
constexpr ULONGLONG kLeadMostMs = 700;  // the game is asked no later than this after first person was wanted
std::atomic<float> g_glideSeconds{0.f};   // how long a glide takes; 0: none (until the mod says)
std::atomic<ULONGLONG> g_glideLive{0};    // the frames are looked at until then (GetTickCount64)
std::atomic<bool> g_glideOn{false};       // a glide is under way: the frames are looked at until it is over
std::atomic<ULONGLONG> g_glideAllow{0};   // a cut is glided over until then ...
std::atomic<int> g_glideShape{0};         // ... in this shape (glidefx::Shape)
// He looks behind with R3, and it is the game that turns the view (viceGlideR3): its cut, a frame or a few after the button,
// is glided over as a turn round, and so is the one back. Claus, Jan 1: "too aggressive of a switch. It needs to be smoother."
constexpr ULONGLONG kFlipMs = 400;
constexpr float kFlipTimes = 1.75f, kFlipBack = 0.85f;  // half a turn in so many of a glide's seconds; back in this much of it
std::atomic<ULONGLONG> g_flipUntil{0};
std::atomic<bool> g_flipAhead{false};     // it is the way back
std::atomic<float> g_flipSaid[2];         // seconds, as the mod says: behind, and ahead again (0: the above)
std::atomic<uint32_t> g_r3Edges{0};       // how often R3 went down or up; odd: it is down
std::atomic<int> g_r3Whose{0};            // whose look behind it is: 0 the drift camera's, 1 a view from inside, 2 an aircraft's, 3 the game's
std::atomic<ULONGLONG> g_glideSeen{0};    // when the camera's thread last had a frame for it
std::atomic<bool> g_leadAsk{false};       // the camera's thread's word on the way in: ask the game now
std::atomic<uint32_t> g_glideFrames{0}, g_glideWrote{0}, g_glideBegun{0}, g_glideLed{0};  // for the log
std::atomic<float> g_glideFar{0.f};
std::atomic<int64_t> g_glideTicks{0};
struct Lead {  // the way into first person: whose eyes, where they are in the vehicle's own axes, and until when
    uint8_t* body = nullptr;
    Vec eyes;  // right, forward, up from the vehicle's place
    ULONGLONG until = 0;
};
Lead g_lead;
std::atomic_flag g_leadLock = ATOMIC_FLAG_INIT;
Lead lead() {
    while (g_leadLock.test_and_set(std::memory_order_acquire)) {}
    const Lead l = g_lead;
    g_leadLock.clear(std::memory_order_release);
    return l;
}
void leadSet(const Lead& l) {
    while (g_leadLock.test_and_set(std::memory_order_acquire)) {}
    g_lead = l;
    g_leadLock.clear(std::memory_order_release);
}
inline glidefx::Vec toGlide(Vec v) { return {v.x, v.y, v.z}; }
inline Vec fromGlide(glidefx::Vec v) { return {v.x, v.y, v.z}; }

// ---- the drift camera as it comes in (ViceFlight.h) -----------------------------------------------------------------
// His word, Dec 31, 5:06 PM, on getting into a car from the foot camera, after the drift camera had learned to begin
// where the game's view looks: "the foot to drift isnt smooth enought yet", while getting out "is very smooth". His
// log of those: the swing round the car was calm, but the camera's place still went over from the game's own to the
// drift camera's in a third of a second, inside the game's follow camera, and one frame in each had the picture half a
// metre from where the frame before left it: something of the game's own showed through there (it blends its own
// cameras as the player sits down, on a frame of its own making).
// Getting out is one move made here, on the finished frame: the picture goes on from where it was and closes in on
// the new view. So now getting in is the same move the other way. The drift camera comes in whole, on one frame, and
// says which (viceChaseFrame); that frame is a change of view like any other here, glided over from wherever the
// picture was, at the speed it had. And for a moment after it this frame is looked at: where the game shows
// something else than the drift camera wrote, the drift camera's frame is put in its place; after kShowLeastMs, until
// the game shows it by itself for kShowAgree frames in a row, or kShowMostMs are up. Only the gameplay director's
// own picture is touched (not a scene's), and only on a frame the drift camera placed for this very frame.
// The same after the game changes the follow camera it shows under the drift camera (a walker's for a vehicle's):
// it may go from the one to the other over a moment, with the old one's own frame at one end.
// What happened is kept frame by frame for the log (Trace): the next of his drives says what the game does there.
constexpr uint32_t kShowLeastMs = 1500, kShowMostMs = 4000;   // of the game's time
constexpr int kShowAgree = 10;
constexpr float kShowSame = 0.002f;      // metres, and
constexpr float kShowSameTurn = 3.5e-4f; // radians (0.02 degrees): nearer than these the two frames are the same one
constexpr float kOwnMost = 0.5f;         // metres from the gameplay director's frame: further off, the frame is another's
constexpr float kMineMost = 0.25f;       // metres from the drift camera's, and
constexpr float kMineMostTurn = 0.05f;   // radians (3 degrees): no further off, the frame is the drift camera's (shaken, at most)
struct Drift {  // the drift camera's last word
    ViceChaseFrame f{};
    uint32_t arrival = 0;  // how many times it has come in
    uint32_t watch = 0;    // ... and the game has changed its follow camera under it
};
Drift g_drift;
std::atomic_flag g_driftLock = ATOMIC_FLAG_INIT;
std::atomic<bool> g_showOn{true};
std::atomic<uint32_t> g_glideHad{0};     // ms of the game's time the frames have been looked at without a break
Drift drift() {
    while (g_driftLock.test_and_set(std::memory_order_acquire)) {}
    const Drift d = g_drift;
    g_driftLock.clear(std::memory_order_release);
    return d;
}

// One arrival, or one change of view the picture jolted in, frame by frame: the frames before it (kTraceLead of them)
// and after it. Written by the camera's thread while STATE is 1, said by the script's thread when it is 2 (traceTick),
// which sets it free again.
constexpr int kTraceRows = 128, kTraceLead = 8;
struct TraceRow {
    uint16_t ms = 0;    // the frame's length, as the glide was told it
    float gap = -1;     // metres the game's own picture was off the drift camera's; -1: not looked at
    float turn = 0;     // ... and degrees
    float step = 0;     // metres the picture went on this frame, as it left here
    float spin = 0;     // ... and degrees it turned
    float all = 0;      // metres a second the picture's going changed by since the frame before,
    float jolt = 0;     // ... over what the camera did of itself,
    float twist = 0;    // ... and its turning, degrees a second
    bool put = false;   // the drift camera's frame was put in the game's place
    bool began = false; // a glide, or the way into first person, began on this frame
};
struct Trace {
    std::atomic<int> state{0};
    int rows = 0, lead = 0;
    TraceRow row[kTraceRows];
    float way = 0, takes = 0, off = 0, goes = 0, times = 0;  // the glide (metres, seconds); the follow camera off the picture, degrees
    bool came = false;  // it is an arrival (not only the game changing its follow camera under the drift camera)
    bool jolted = false;  // ... or none of those: a change of view the picture jolted in (kJolt)
    int put = 0;        // frames the drift camera's frame was put in
    int own = -1;       // the first frame after the arrival on which the game showed it by itself
    int swap = -1;      // the first frame after it on which the game had changed its follow camera
    int end = 0;        // 1: the game shows it by itself; 2: the time was up; 3: the drift camera let go; 4: another's
                        // picture; 5: the frames stopped coming; 0: the record's rows were full before any of those
};
Trace g_trace;
std::atomic<uint32_t> g_arrivals{0}, g_shows{0};  // for the log: how often it came in, and how often the frame was put right
// How even the picture went while changes of view were glided over, for the log: the most its going and its turning
// changed from one frame to the next, and with more than this (metres, degrees a second) the frames are said as well.
std::atomic<float> g_joltMost{0.f}, g_twistMost{0.f};
constexpr float kJolt = 15, kTwist = 100;

inline float degreesBetween(Vec a, Vec b) {
    return std::acos(std::clamp(airfx::dot(a, b), -1.f, 1.f)) * 57.29578f;
}
// How the picture turned after R3 was let go of (0) or went down (1), for the log: degrees from where it looked then, at
// each tenth of a second. Filled by the camera's thread while STATE is 1, said by the script's thread when it is 2.
struct Turned {
    std::atomic<int> state{0};
    int whose = 0, n = 0;
    Vec from;
    float time = 0, spin = 0, twist = 0, after[12] = {};
    void done() { state.store(2, std::memory_order_release); }
};
Turned g_turned[2];

struct Glider {  // the game's camera thread's own (g_busy)
    glidefx::Glide glide;
    Packed was{};
    uint32_t ms = 0, since = 0;
    bool live = false;
    // the drift camera's way in: the arrival last seen, and the frame is looked at since then (SHOW)
    uint32_t arrival = 0, watch = 0, showSince = 0;
    bool show = false, tracing = false;
    int agree = 0;
    Peek atShown;
    bool mine = false;  // the frame before was the drift camera's
    // the picture as it left here on the frame before, how it went and turned, and the camera (for the trace), and the
    // last few frames' rows
    Pose out{};
    Vec outGoes, outTurns, goes, turns;
    int outHas = 0;     // 1: the frame before is known; 2: and how it went
    bool beganWas = false;
    Pose in{};
    TraceRow lead[kTraceLead];
    int leads = 0;
    uint32_t edges = 0;  // R3's, as far as they are seen (g_turned)
    void turned(float dt, Vec now, float twist) {  // the picture looks NOW this way; its turning changed by TWIST (degrees a second)
        if (const uint32_t n = g_r3Edges.load(std::memory_order_acquire); n != edges) {
            edges = n;
            for (Turned& t : g_turned)
                if (t.state.load(std::memory_order_relaxed) == 1) t.done();  // (let go of before it was all the way round)
            Turned& t = g_turned[n & 1];
            if (t.state.load(std::memory_order_acquire) == 0) {
                t.whose = g_r3Whose.load(std::memory_order_relaxed), t.n = 0, t.time = t.spin = t.twist = 0;
                t.from = out.forward.vec();
                t.state.store(1, std::memory_order_relaxed);
            }
        }
        for (Turned& t : g_turned) {
            if (t.state.load(std::memory_order_relaxed) != 1) continue;
            t.time += dt, t.twist = std::max(t.twist, twist);
            t.spin = std::max(t.spin, degreesBetween(out.forward.vec(), now) / dt);
            for (; t.n < 12 && t.time >= 0.1f * float(t.n + 1) - 0.005f; t.n++) t.after[t.n] = degreesBetween(t.from, now);
            if (t.n == 12) t.done();
        }
    }
    void stop() {
        glide.reset(), live = false, show = mine = beganWas = false, outHas = 0, leads = 0;
        if (tracing) tracing = false, g_trace.end = g_trace.end ? g_trace.end : 5, g_trace.state.store(2, std::memory_order_release);
        g_glideOn.store(false, std::memory_order_relaxed), g_glideHad.store(0, std::memory_order_relaxed);
    }
} g_glider;
// How a picture turned from WAS to IS in DT seconds: radians a second, about the world's axes.
inline Vec turning(const Pose& was, const Pose& is, float dt) {
    return (airfx::cross(was.right.vec(), is.right.vec()) + airfx::cross(was.forward.vec(), is.forward.vec()) +
            airfx::cross(was.up.vec(), is.up.vec())) * (0.5f / dt);
}
// A record begins (Trace), with the last few frames there were, unless the one before isn't said yet.
bool record(Glider& k, const ViceChaseFrame& f, bool came) {
    int free = 0;
    if (k.tracing || !g_trace.state.compare_exchange_strong(free, 1, std::memory_order_acquire)) return false;
    Trace& t = g_trace;
    k.tracing = true;
    t.rows = t.lead = std::min(k.leads, kTraceLead);
    for (int i = 0; i < t.lead; i++) t.row[i] = k.lead[(k.leads - t.lead + i) % kTraceLead];
    t.way = t.takes = 0, t.put = 0, t.own = t.swap = -1, t.end = 0, t.off = f.off, t.times = f.times;
    t.came = came, t.jolted = false;
    t.goes = std::sqrt(f.goes[0] * f.goes[0] + f.goes[1] * f.goes[1] + f.goes[2] * f.goes[2]);
    return true;
}

// FRAME as above, after the air camera had it.
void glideFrame(uint8_t* frame, uintptr_t from, ULONGLONG now) {
    Glider& k = g_glider;
    auto* base = static_cast<uint8_t*>(pGameBase());
    const uintptr_t at = from - reinterpret_cast<uintptr_t>(base);
    if (at != kManagerCall + 5 && at < kImageSize) return;  // the manager's call alone, as above
    g_glideSeen.store(now, std::memory_order_relaxed);
    uint32_t ms;
    float step, lens;
    Pose game;
    memcpy(&ms, base + kGameMs, 4), memcpy(&step, base + kGameStep, 4);
    memcpy(&game, frame, sizeof(game)), memcpy(&lens, frame + kLens, 4);
    if (!sound(game) || !std::isfinite(lens)) return k.stop();
    const float had = lens;  // (the frame's own, as it came)

    // The drift camera's way in (above). OURS: it placed a whole frame for this very frame.
    const Drift d = drift();
    const bool ours = d.f.whole && d.f.ms == ms;
    bool sure = false, arrives = false, put = false;
    TraceRow row;
    const bool came = ours && d.arrival != k.arrival, swapped = ours && d.watch != k.watch;
    if (came || swapped) {
        k.arrival = d.arrival, k.watch = d.watch, k.show = true, k.showSince = ms, k.agree = 0;
        if (came) g_arrivals.fetch_add(1, std::memory_order_relaxed);
        record(k, d.f, came);
        if (swapped && k.tracing && g_trace.swap < 0) g_trace.swap = g_trace.rows - g_trace.lead;
    }
    // how far the frame in hand is from the drift camera's for this frame
    Pose mine;
    memcpy(&mine, d.f.pose, sizeof(mine));
    const bool has = ours && sound(mine);
    const Vec gap = has ? between(mine.at, game.at) : Vec{}, turn = mine.forward.vec() - game.forward.vec(),
              tilt = mine.up.vec() - game.up.vec();
    const auto within = [&](float metres, float radians) {
        return has && airfx::dot(gap, gap) < metres * metres && airfx::dot(turn, turn) < radians * radians &&
               airfx::dot(tilt, tilt) < radians * radians;
    };
    if (k.show) {
        // the frame in hand: is it the gameplay director's own (and not a scene's)? Only that one is ours to change,
        // or to glide into or out of.
        uint64_t director = 0;
        Pose shown;
        memcpy(&director, base + kDirector, 8);  // (a cell of the game's own image, read when the hook went in)
        const bool own = director >= 0x10000 &&
                         peek(k.atShown, reinterpret_cast<uint8_t*>(director) + kDirectorFrame, &shown, sizeof(shown)) &&
                         sound(shown) && airfx::dot(between(shown.at, game.at), between(shown.at, game.at)) < kOwnMost * kOwnMost;
        int end = 0;
        if (!own) {
            end = 4;
        } else if (!has) {
            end = 3, sure = true;  // the drift camera let go, or stands aside: back to the game's own picture, glided over
        } else if (ms - k.showSince > kShowMostMs) {
            end = 2, sure = true;
        } else {
            if (came) sure = arrives = true;  // the view changes on this very frame
            row.gap = length(gap), row.turn = degreesBetween(mine.forward.vec(), game.forward.vec());
            if (within(kShowSame, kShowSameTurn)) {
                if (k.tracing && g_trace.own < 0) g_trace.own = g_trace.rows - g_trace.lead;
                if (++k.agree >= kShowAgree && ms - k.showSince > kShowLeastMs) end = 1;
            } else {
                k.agree = 0;
                if (g_showOn.load(std::memory_order_relaxed)) {
                    game = mine, put = row.put = true;
                    if (d.f.lens >= 20 && d.f.lens <= 120) lens = d.f.lens;
                    g_shows.fetch_add(1, std::memory_order_relaxed);
                    if (k.tracing) g_trace.put++;
                }
            }
        }
        if (end) {
            k.show = false;
            if (k.tracing) g_trace.end = end;  // (the record goes on to the end of the glide, or of its rows)
        }
    }

    glidefx::In f;
    f.right = toGlide(game.right.vec()), f.forward = toGlide(game.forward.vec()), f.up = toGlide(game.up.vec());
    f.lens = lens;
    // the time since the last frame, as the air camera has it
    const uint32_t passed = k.live ? ms - k.ms : 0;
    f.fresh = !k.live || passed > 250;
    if (!f.fresh && passed) {
        f.dt = std::isfinite(step) && step >= 0.0005f && step <= 0.25f ? step : float(passed) * 0.001f;
        if (float(passed) > f.dt * 1500.f + 1.5f) f.dt = float(passed) * 0.001f;
        f.step = toGlide(between(k.was, game.at));
    }
    if (f.fresh) k.since = ms, k.outHas = 0, k.leads = 0, k.mine = false, k.edges = g_r3Edges.load(std::memory_order_relaxed);
    k.ms = ms, k.live = true;
    g_glideHad.store(ms - k.since, std::memory_order_relaxed);
    if (f.fresh || passed) k.was = game.at;
    f.seconds = g_glideSeconds.load(std::memory_order_relaxed);
    if (now < g_glideAllow.load(std::memory_order_relaxed)) f.allow = g_glideShape.load(std::memory_order_relaxed);
    if (now < g_flipUntil.load(std::memory_order_acquire)) {
        const bool ahead = g_flipAhead.load(std::memory_order_relaxed);
        const float said = g_flipSaid[ahead].load(std::memory_order_relaxed);
        f.flip = said > 0 ? said : f.seconds * kFlipTimes * (ahead ? kFlipBack : 1.f), f.side = ahead ? -1.f : 1.f;
    }
    if (sure) {
        // the view changes on this very frame: glided over whatever its size; coming in, in the drift camera's own
        // time, and from the picture's going so far to the vehicle's
        f.cut = true, f.allow = glidefx::EVEN;
        if (arrives) {
            f.seconds *= std::isfinite(d.f.times) ? std::clamp(d.f.times, 0.5f, 4.f) : 1.f;
            f.known = true, f.goes = {d.f.goes[0], d.f.goes[1], d.f.goes[2]};
        }
    }
    // The drift camera's frame two times in a row, put in here or shown by the game itself: that is the very same camera,
    // however fast it went in between (he looks round with the stick), and no change of view.
    const bool isMine = put || within(kMineMost, kMineMostTurn);
    f.same = isMine && k.mine && !sure;
    if (f.fresh || passed) k.mine = isMine;
    // on the way into first person: where the eyes are from here, by the vehicle's place on this frame
    const Lead l = lead();
    const bool leading = l.body && now < l.until;
    if (leading) {
        Peek once;  // (the vehicle was there when the script asked, a moment ago: looked at the careful way)
        Pose car;
        if (peek(once, l.body + kBody, &car, sizeof(car)) && sound(car)) {
            f.lead = true;
            f.to = toGlide(between(game.at, car.at) + car.right.vec() * l.eyes.x + car.forward.vec() * l.eyes.y +
                           car.up.vec() * l.eyes.z);
        }
    }
    const int glides = k.glide.begun(), leads = k.glide.led();
    const glidefx::Out o = k.glide.step(f);
    // (a long glide, the slider near its most, goes on past the two seconds the frames are looked at after he got out)
    g_glideOn.store(k.glide.on() || k.glide.leading(), std::memory_order_relaxed);
    if (leading && (!f.lead || k.glide.asks())) g_leadAsk.store(true, std::memory_order_relaxed);
    g_glideFrames.fetch_add(1, std::memory_order_relaxed);
    g_glideBegun.store(static_cast<uint32_t>(k.glide.begun()), std::memory_order_relaxed);
    g_glideLed.store(static_cast<uint32_t>(k.glide.led()), std::memory_order_relaxed);
    g_glideFar.store(k.glide.way(), std::memory_order_relaxed);
    Pose out = game;
    if (o.changed) {
        out.right.set(fromGlide(o.right)), out.forward.set(fromGlide(o.forward)), out.up.set(fromGlide(o.up));
        out.at = moved(game.at, fromGlide(o.move));
        if (!sound(out) || !std::isfinite(o.lens)) return k.stop();
    }
    // (for the log: how the picture went on this frame as it leaves here, and how evenly)
    if (passed || f.fresh) {
        row.ms = static_cast<uint16_t>(std::clamp(f.dt * 1000.f + 0.5f, 0.f, 65535.f));
        row.began = k.glide.begun() != glides || k.glide.led() != leads;
        const bool gliding = k.glide.on() || k.glide.leading() || row.began || k.beganWas;
        bool jolted = false;
        if (k.outHas) {
            const Vec went = between(k.out.at, out.at);
            row.step = length(went), row.spin = degreesBetween(k.out.forward.vec(), out.forward.vec());
            if (f.dt > 0) {
                const Vec goes = went * (1 / f.dt), turns = turning(k.out, out, f.dt);
                k.turned(f.dt, out.forward.vec(), k.outHas > 1 ? length(turns - k.outTurns) * 57.29578f : 0.f);
                const Vec in = fromGlide(f.step) * (1 / f.dt), inTurns = turning(k.in, game, f.dt);
                if (k.outHas > 1) {
                    // (what the camera did of itself is none of the glide's, unless the camera is another one)
                    const bool anew = row.began || k.beganWas || sure;
                    row.all = length(goes - k.outGoes);
                    row.jolt = std::max(row.all - (anew ? 0.f : length(in - k.goes)), 0.f);
                    row.twist = std::max(length(turns - k.outTurns) - (anew ? 0.f : length(inTurns - k.turns)), 0.f) * 57.29578f;
                    jolted = gliding && (row.jolt > kJolt || row.twist > kTwist || row.all > 2 * kJolt);
                    if (gliding) {
                        if (row.jolt > g_joltMost.load(std::memory_order_relaxed)) g_joltMost.store(row.jolt, std::memory_order_relaxed);
                        if (row.twist > g_twistMost.load(std::memory_order_relaxed)) g_twistMost.store(row.twist, std::memory_order_relaxed);
                    }
                }
                k.outGoes = goes, k.outTurns = turns, k.goes = in, k.turns = inTurns, k.outHas = 2;
            }
        } else {
            k.outHas = 1;
        }
        k.out = out, k.in = game, k.beganWas = row.began;
        if (jolted && record(k, d.f, false)) g_trace.jolted = true, g_trace.way = k.glide.way(), g_trace.takes = k.glide.takes();
        if (k.tracing) {
            Trace& t = g_trace;
            if (arrives && k.glide.begun() != glides) t.way = k.glide.way(), t.takes = k.glide.takes();
            if (t.rows < kTraceRows) t.row[t.rows++] = row;
            if (t.rows >= kTraceRows || (!k.show && !k.glide.on() && t.rows - t.lead > kShowAgree)) {
                k.tracing = false, k.leads = 0;
                g_trace.state.store(2, std::memory_order_release);
            }
        } else {
            k.lead[k.leads++ % kTraceLead] = row;
            if (k.leads >= 2 * kTraceLead) k.leads -= kTraceLead;
        }
    }
    if (!o.changed && !put) return;
    memcpy(frame, &out, sizeof(out));
    const float lensOut = o.changed ? o.lens : lens;
    if (lensOut != had) memcpy(frame + kLens, &lensOut, 4);
    g_glideWrote.fetch_add(1, std::memory_order_relaxed);
}

std::atomic<int> g_inside{0};  // threads in onFrame now
VF_MS_ABI void onFrame(uint8_t* frame, uintptr_t from) {
    const bool flying = g_craft.load(std::memory_order_relaxed) != nullptr;
    const ULONGLONG now = g_glideSeconds.load(std::memory_order_relaxed) > 0 ? GetTickCount64() : 0;
    const bool gliding = now && (now < g_glideLive.load(std::memory_order_relaxed) ||
                                 g_glideOn.load(std::memory_order_relaxed));
    if (!flying && !gliding) return;  // neither flying nor driving: that was all
    g_inside.fetch_add(1);
    if (frame && !g_busy.test_and_set(std::memory_order_acquire)) {
        const int64_t t0 = perfNow();
        // (looked at again: from here on onUnload waits for this thread)
        const Why why = !flying ? OFF : g_craft.load(std::memory_order_acquire) ? placeCamera(frame, from) : NO_CRAFT;
        const int64_t took = perfNow() - t0;
        if (flying) g_tally.by[why].fetch_add(1, std::memory_order_relaxed);
        if (flying && why != OTHER_CALL && why != NO_CRAFT) {
            g_tally.frames.fetch_add(1, std::memory_order_relaxed), g_tally.ticks.fetch_add(took, std::memory_order_relaxed);
            if (took > g_tally.most.load(std::memory_order_relaxed)) g_tally.most.store(took, std::memory_order_relaxed);
            if (double(took) * perfUs() > 50) g_tally.slow.fetch_add(1, std::memory_order_relaxed);
            g_lastWhy.store(why, std::memory_order_relaxed);
        }
        if (gliding) {
            glideFrame(frame, from, now);
            g_glideTicks.fetch_add(perfNow() - t0 - took, std::memory_order_relaxed);
        } else if (g_glider.live) {
            g_glider.stop();
        }
        g_busy.clear(std::memory_order_release);
    }
    g_inside.fetch_sub(1);
}

// ---- the hook ------------------------------------------------------------------------------------------------------
// The manager's call (E8 and how far to go) is pointed at this thunk, and back when the plugin goes. The thunk keeps
// every register the hand-off may read, hands the frame and the address the call returns to to onFrame, and jumps on to
// where the call went before, with the manager's own return address still on the stack. So the hand-off itself never
// runs from this module's code. The thunk's two pages (its code; and two cells, onFrame's address and the hand-off's)
// stay for the life of the process: a thread may be on its way through.
//
// ViceHook's hookInstall on the hand-off itself was the way up to 0.1.2. On the first PC it was tried on, ViceHook 0.24.0
// answered 0 and not why. This way needs nothing of ViceHook's but its guarded read.
constexpr size_t kThunkPages = 8192, kCellAt = 4096, kRetAt = kCellAt - 1;
void frameThunk(uint8_t* out) {
    uint8_t* p = out;
    const auto put = [&](std::initializer_list<uint8_t> bytes) { for (uint8_t b : bytes) *p++ = b; };
    put({0x9C, 0x50, 0x51, 0x52, 0x41, 0x50, 0x41, 0x51, 0x41, 0x52, 0x41, 0x53});  // pushfq; push rax rcx rdx r8-r11
    put({0x48, 0x81, 0xEC, 0x88, 0, 0, 0});                                         // sub rsp, 88h: the stack aligned
    for (int x = 0; x < 6; x++) put({0xF3, 0x0F, 0x7F, uint8_t(0x44 | x << 3), 0x24, uint8_t(0x20 + 16 * x)});
    put({0x48, 0x8B, 0x94, 0x24, 0xC8, 0, 0, 0});                                   // mov rdx, [rsp+C8h]: back to where
    const auto cell = [&](size_t at) {  // [rip + how far the cell is]
        const int32_t rel = static_cast<int32_t>(out + at - (p + 4));
        memcpy(p, &rel, 4), p += 4;
    };
    put({0xFF, 0x15}), cell(kCellAt);                                               // call [onFrame]
    for (int x = 0; x < 6; x++) put({0xF3, 0x0F, 0x6F, uint8_t(0x44 | x << 3), 0x24, uint8_t(0x20 + 16 * x)});
    put({0x48, 0x81, 0xC4, 0x88, 0, 0, 0});
    put({0x41, 0x5B, 0x41, 0x5A, 0x41, 0x59, 0x41, 0x58, 0x5A, 0x59, 0x58, 0x9D});
    put({0xFF, 0x25}), cell(kCellAt + 8);                                           // jmp [the hand-off]
    out[kRetAt] = 0xC3;  // ret: what the thunk calls once the plugin is gone
}

bool g_hookIn;
const char* g_hookWhy;             // why it isn't in; tried once a load
uint8_t* g_thunk;
uint8_t g_callWas[8], g_callNow[8];  // the 8 bytes the manager's call begins, as they were and as we made them

// Two pages of our own that a call at FROM can reach (2 GB either way). Null when none is free.
uint8_t* pagesNear(const uint8_t* from) {
    constexpr uintptr_t kGrain = 0x10000;  // Windows hands out addresses in steps of 64 KB
    const uintptr_t mid = reinterpret_cast<uintptr_t>(from) & ~(kGrain - 1);
    for (uintptr_t i = 1; i < 0x7000; i++)
        for (const uintptr_t at : {mid - i * kGrain, mid + i * kGrain}) {
            auto* p = static_cast<uint8_t*>(
                VirtualAlloc(reinterpret_cast<void*>(at), kThunkPages, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE));
            if (!p) continue;
            const int64_t far_ = reinterpret_cast<int64_t>(p) - reinterpret_cast<int64_t>(from);
            if (far_ > -0x7FFF0000ll && far_ < 0x7FFF0000ll) return p;
            VirtualFree(p, 0, MEM_RELEASE);
        }
    return nullptr;
}

// The 8 bytes at AT from HAVE to WANT in one write, so a thread there runs the old call or the new one. AT is a multiple
// of 8. False when they aren't HAVE (any more), or Windows won't have the code changed.
static_assert(kManagerCall % 8 == 0, "the call lies in one 8-byte cell");
bool swapCall(uint8_t* at, const uint8_t* have, const uint8_t* want) {
    LONG64 from, to;
    memcpy(&from, have, 8), memcpy(&to, want, 8);
    DWORD was, tmp;
    if (!VirtualProtect(at, 8, PAGE_EXECUTE_READWRITE, &was)) return false;
    const LONG64 seen = InterlockedCompareExchange64(reinterpret_cast<volatile LONG64*>(at), to, from);
    VirtualProtect(at, 8, was, &tmp);
    FlushInstructionCache(GetCurrentProcess(), at, 8);
    return seen == from;
}

bool knownBuild(char* said, size_t cap) {
    const uint32_t stamp = pGameVersion ? pGameVersion() : 0;
    char name[64] = "";
    if (pGameBuildName) pGameBuildName(name, static_cast<int>(sizeof(name)) - 1);
    name[sizeof(name) - 1] = 0;
    snprintf(said, cap, "%s, timestamp %u", name[0] ? name : "a build ViceHook has no name for",
             static_cast<unsigned>(stamp));
    return stamp == kBuildStamp || strstr(name, "1.0.2.1") != nullptr;
}

// NULL when the hook is in, else why not (plain words, no quotes: it goes into a JSON string).
const char* hookFrame() {
    if (g_hookIn) return nullptr;
    if (g_hookWhy) return g_hookWhy;
    if (!pGameBase || !pMemRead || !(pGameVersion || pGameBuildName))
        return g_hookWhy = "ViceHook is too old for the air camera";
    char said[128];
    if (!knownBuild(said, sizeof(said))) {
        log(VF_WHAT " is known in game build 1.0.2.1 only; ViceHook says this one is %s", said);
        return g_hookWhy = "this game build isn't 1.0.2.1, the one the air camera is known in";
    }
    auto* base = static_cast<uint8_t*>(pGameBase());
    uint8_t head[9], lead[16];
    uint64_t director;
    if (!base || !pMemRead(base + kHandOff, head, sizeof(head)) || !pMemRead(base + kDirector, &director, 8) ||
        !pMemRead(base + kManagerCall - 8, lead, sizeof(lead)))
        return g_hookWhy = "the game's camera can't be read";
    if (memcmp(lead, kManagerLead, 8) != 0 || lead[8] != 0xE8) {
        log(VF_WHAT " can't be used: the camera manager isn't as game build 1.0.2.1 has it (%02X %02X .. %02X)",
            lead[0], lead[1], lead[8]);
        return g_hookWhy = "the game's camera manager isn't as build 1.0.2.1 has it";
    }
    for (const uintptr_t rva : {kViewState, kGuidToVehicle}) {
        uint8_t b = 0;
        if (!pMemRead(base + rva, &b, 1) || b == 0xCC || b == 0x00) {
            log(VF_WHAT " can't be used: no function at +0x%llX", static_cast<unsigned long long>(rva));
            return g_hookWhy = "a function the air camera needs isn't where build 1.0.2.1 has it";
        }
    }
    uint8_t* const call = base + kManagerCall;
    int32_t rel;
    memcpy(&rel, lead + 9, 4);
    uint8_t* const to = call + 5 + rel;
    const uintptr_t toRva = reinterpret_cast<uintptr_t>(to) - reinterpret_cast<uintptr_t>(base);
    // Another camera mod may be there already, with a jump at the hand-off's start (Low Cam, BBC First Person) or with
    // this same call led through itself. Ours goes before it and passes the frame on, so both work.
    const bool led = toRva >= kImageSize, jump = head[0] == 0xE9 || (head[0] == 0xFF && head[1] == 0x25);
    if (!led && toRva != kHandOff) {
        log(VF_WHAT " can't be used: the camera manager's call goes to +0x%llX, not to the hand-off",
            static_cast<unsigned long long>(toRva));
        return g_hookWhy = "the game's camera manager isn't as build 1.0.2.1 has it";
    }
    if (!jump && memcmp(head, kHandOffHead, sizeof(head)) != 0) {
        log(VF_WHAT " can't be used: the game's hand-off isn't as build 1.0.2.1 has it (%02X %02X %02X %02X %02X)",
            head[0], head[1], head[2], head[3], head[4]);
        return g_hookWhy = "the game's camera hand-off isn't as build 1.0.2.1 has it";
    }
    if (!g_thunk) {
        uint8_t* const pages = pagesNear(call);
        if (!pages) {
            log(VF_WHAT " can't be used: no free memory within 2 GB of the game's camera manager");
            return g_hookWhy = "no memory near the game for the air camera";
        }
        frameThunk(pages);
        DWORD was;
        if (!VirtualProtect(pages, kCellAt, PAGE_EXECUTE_READ, &was)) {
            VirtualFree(pages, 0, MEM_RELEASE);
            log(VF_WHAT " can't be used: Windows won't let its code run");
            return g_hookWhy = "Windows won't let the air camera's code run";
        }
        FlushInstructionCache(GetCurrentProcess(), pages, kCellAt);
        g_thunk = pages;
    }
    void* const cells[2] = {reinterpret_cast<void*>(&onFrame), to};
    memcpy(g_thunk + kCellAt, cells, sizeof(cells));
    memcpy(g_callWas, lead + 8, 8), memcpy(g_callNow, g_callWas, 8);
    rel = static_cast<int32_t>(g_thunk - (call + 5));
    memcpy(g_callNow + 1, &rel, 4);
    if (!swapCall(call, g_callWas, g_callNow)) {
        log(VF_WHAT " can't be used: the camera manager's call can't be changed");
        return g_hookWhy = "the game's code can't be changed";
    }
    g_hookIn = true;
    log(VF_WHAT " is ready (%s)%s", said,
        led || jump ? "; another mod's hook on the game's camera goes on after it" : "");
    return nullptr;
}

// ---- events (script thread) ----------------------------------------------------------------------------------------

double field(const char* json, const char* key, double fallback) {
    char k[32];
    snprintf(k, sizeof(k), "\"%s\":", key);
    const char* p = strstr(json, k);
    if (!p) return fallback;
    char* end = nullptr;
    const double v = strtod(p + strlen(k), &end);
    return end != p + strlen(k) && std::isfinite(v) ? v : fallback;
}

std::atomic<bool> g_say{false};
std::atomic<int> g_kind{0};

void sayHello() {
    char json[96];
    snprintf(json, sizeof(json), "{\"version\":%d,\"build\":\"%s\"}", kProtocol, MG_VERSION_STR);
    pEmit(VF_EVENTS "plugin", json);
}
void onHello(const char*, const char*, void*) { sayHello(); }

void onState(const char*, const char* json, void*) {
    if (!json) return;
    Word w;
    const int kind = static_cast<int>(field(json, "kind", 0));
    w.kind = kind == 1 || kind == 2 ? kind : 0;
    w.on = w.kind && field(json, "on", 0) > 0, w.looking = field(json, "look", 0) > 0, w.stunt = field(json, "stunt", 0) > 0;
    w.height = static_cast<float>(std::clamp(field(json, "high", -1), -1.0, 5000.0));
    if (pGameBase) memcpy(&w.ms, static_cast<uint8_t*>(pGameBase()) + kGameMs, 4);
    if (w.kind) w.set = g_set[w.kind - 1];
    while (g_wordLock.test_and_set(std::memory_order_acquire)) {}
    w.count = g_word.count + 1;
    if (!w.kind) w.set = g_word.set;  // (on the way out the picture stays the one it was)
    g_word = w;
    g_wordLock.clear(std::memory_order_release);
    g_wantFirst = w.kind && field(json, "first", 0) > 0;
    g_kind = w.kind, g_say = field(json, "say", 0) > 0;
    g_stateAt.store(GetTickCount64(), std::memory_order_relaxed);
}

// The picture for one kind of aircraft; what isn't named stays at its starting value. Each is held to what makes sense.
void onSet(const char*, const char* json, void*) {
    if (!json) return;
    const int kind = static_cast<int>(field(json, "kind", 0));
    if (kind != 1 && kind != 2) return;
    airfx::Settings s = kind == 1 ? airfx::helicopter() : airfx::plane();
    const auto number = [json](float& v, const char* name, float low, float high, float unit = 1) {
        v = std::clamp(static_cast<float>(field(json, name, double(v / unit))), low, high) * unit;
    };
    number(s.look, "look", -10, 40, kDeg), number(s.below, "below", -10, 25, kDeg), number(s.back, "back", 0.35f, 3);
    number(s.lowLook, "low_look", -10, 60, kDeg), number(s.lowBelow, "low_below", -10, 25, kDeg);
    number(s.lowHigh, "low_high", 1, 300), number(s.lowFull, "low_full", 0, 300);
    number(s.lowFast, "low_fast", 1, 200), number(s.lowSlow, "low_slow", 0, 200);
    number(s.fastLook, "fast_look", -10, 40, kDeg), number(s.fastBack, "fast_back", 0.5f, 2.5f);
    number(s.fastLens, "fast_lens", 0, 25);
    number(s.fastFrom, "fast_from", 0, 300), number(s.fastFull, "fast_full", 1, 400);
    number(s.climb, "climb", 0, 1), number(s.climbMost, "climb_most", 0, 30, kDeg);
    number(s.bank, "bank", 0, 1);
    number(s.shake, "shake", 0, 1), number(s.swing, "swing", 0, 1);
    number(s.lens, "lens", -20, 30), number(s.fixed, "fixed", 0, 1), number(s.loose, "loose", 0, 1), number(s.stay, "stay", 0, 1);
    number(s.tiltTime, "tilt_time", 0.05f, 3), number(s.placeTime, "place_time", 0.1f, 5);
    g_set[kind - 1] = s;
    while (g_wordLock.test_and_set(std::memory_order_acquire)) {}
    if (g_word.kind == kind) g_word.set = s;
    g_wordLock.clear(std::memory_order_release);
}

// ViceUnleashed, and Vice Shift by itself, say where their drift camera is to be ("on": 1) while they have it up: then
// that is the camera. (An aircraft that isn't on their lists is a car to them.)
void onDriftCam(const char*, const char* json, void*) {
    if (json && strstr(json, "\"on\":1")) g_driftAt.store(GetTickCount64(), std::memory_order_relaxed);
}

// ---- the script ----------------------------------------------------------------------------------------------------

// The game's component that holds the view, and which it is in: third person, first person. Null when it can't be told, as
// while the game loads.
constexpr int32_t kThird = 0, kFirst = 2, kNoRequest = -1;
uint8_t* viewIn(int32_t& mode) {
    auto* base = static_cast<uint8_t*>(pGameBase());
    auto* view = reinterpret_cast<uint8_t* (*)()>(base + kViewState)();
    static Peek atKind, atMode;
    uint64_t vtable = 0;
    return view && peek(atKind, view, &vtable, 8) && vtable == reinterpret_cast<uint64_t>(base + kViewStateVtable) &&
           peek(atMode, view + kViewMode, &mode, 4) ? view : nullptr;
}
bool firstPerson() {
    int32_t mode = kThird;
    return viewIn(mode) && mode == kFirst;
}

// ---- the glide's side of the script (any script of this DLL's: they are run one after the other) ---------------------

// The mod changes the view within MS from now: that cut is glided over, in this shape.
void glideAllow(int shape, ULONGLONG now, unsigned ms) {
    g_glideShape.store(shape, std::memory_order_relaxed);
    g_glideAllow.store(now + ms, std::memory_order_relaxed);
}
// Changes of view are glided over at all; and the frames are looked at, so that a picture can be put on its way.
bool glideOn() { return g_hookIn && g_glideSeconds.load(std::memory_order_relaxed) > 0; }
bool glideSees(ULONGLONG now) { return now - g_glideSeen.load(std::memory_order_relaxed) <= 150; }
// First person is about to be asked for in the vehicle at BODY: the picture sets off for the player's eyes there, and
// the game is asked when leadAsks says so. False when there is no way in (the glide is off, the frames aren't seen,
// the head isn't told): ask at once.
bool leadIn(uint8_t* body, ULONGLONG now) {
    g_leadAsk.store(false, std::memory_order_relaxed);
    leadSet(Lead{});
    if (!body || !glideOn() || !glideSees(now)) return false;
    const Ent me = playerPed();
    Vec head;
    Pose car;
    Peek once;
    if (!me.valid() || !headOf(me, head) || !peek(once, body + kBody, &car, sizeof(car)) || !sound(car)) return false;
    const Vec d = head - world(car.at);
    Lead l;
    l.body = body, l.until = now + kLeadMostMs + 250;
    l.eyes = {airfx::dot(d, car.right.vec()), airfx::dot(d, car.forward.vec()), airfx::dot(d, car.up.vec()) + kEyesUp};
    if (!(airfx::length(l.eyes) < 12)) return false;  // (not a head in this vehicle)
    leadSet(l);
    return true;
}
// On that way: is it time to ask the game? SINCE: when leadIn said yes.
bool leadAsks(ULONGLONG now, ULONGLONG since) {
    return g_leadAsk.load(std::memory_order_relaxed) || now - since >= kLeadMostMs;
}
// The game is asked now: its change of view is glided over, and the way in ends MS from now if it doesn't come.
void leadAsked(ULONGLONG now, unsigned ms) {
    Lead l = lead();
    if (l.body && l.until > now + ms) l.until = now + ms, leadSet(l);
}
void leadOff() { leadSet(Lead{}); }

// First person when the mod wants it, as ViceUnleashed does it in cars: the component takes a request each frame. To give
// it back third person is asked for until it is there, and then the request it had before is put back: with "no request"
// alone the game stays where it is. If the player goes back to third person with the game's own button, that counts.
struct View {  // (script thread)
    bool ours = false, there = false, left = false;
    bool leading = false, asked = false;  // on the way in: the picture is, and the game was asked
    bool waits = false;                   // and before that: until the frames are looked at
    int32_t was = kNoRequest;
    ULONGLONG backBy = 0, goneAt = 0, from = 0, askedAt = 0;
} g_viewing;
void request(uint8_t* view, int32_t mode) {
    int32_t now;
    static Peek at;
    if (peek(at, view + kViewRequest, &now, 4) && now != mode) pMemWrite(view + kViewRequest, &mode, 4);
}
void viewTick(ULONGLONG now, bool flying) {
    View& v = g_viewing;
    const bool asked = flying && g_wantFirst.load() && pMemWrite;
    if (!asked) v.left = false;
    if (!(asked && !v.left) && !v.ours) return;  // (nearly always)
    int32_t mode = kThird;
    uint8_t* const view = viewIn(mode);
    if (asked && !v.left) {
        if (!view) return;
        if (!v.ours || v.backBy) {  // asked for anew (or again, while it was being given back)
            if (!v.ours) {
                static Peek at;
                int32_t was = kNoRequest;
                peek(at, view + kViewRequest, &was, 4);
                v.was = was == kThird || was == kFirst ? kNoRequest : was;
            }
            v.ours = true, v.there = false, v.goneAt = 0;
            // the picture sets off for his eyes first (not when the game is in first person already)
            v.from = now, v.asked = false, v.askedAt = 0;
            v.leading = mode != kFirst && leadIn(g_craft.load(std::memory_order_relaxed), now);
            // (with the game's own camera the frames aren't looked at. They are from now on: a frame or two)
            v.waits = mode != kFirst && !v.leading && glideOn() && !glideSees(now);
        }
        v.backBy = 0;
        if (v.waits) {
            if (mode != kFirst && !glideSees(now) && now - v.from < 250) return;
            v.waits = false;
            if (mode != kFirst) v.leading = leadIn(g_craft.load(std::memory_order_relaxed), now), v.from = now;
        }
        if (mode == kFirst) v.there = true, v.goneAt = 0;
        else if (v.there && !v.goneAt) v.goneAt = now;
        if (v.goneAt && now - v.goneAt > 300) {
            v.left = true;
            pEmit(VF_EVENTS "left", "{}");
        } else {
            if (v.leading && mode != kFirst && !leadAsks(now, v.from)) return;  // on the way in: not asked yet
            if (!v.asked) v.asked = true, v.askedAt = now, leadAsked(now, 250);
            v.leading = false;
            if (mode != kFirst && now - v.askedAt < 1500) glideAllow(glidefx::ARRIVE, now, 300);
            return request(view, kFirst);
        }
    }
    if (v.leading) v.leading = false, leadOff();
    v.waits = false;
    if (!v.backBy) v.backBy = now + 3000;
    if (view && mode != kThird && now < v.backBy) {
        if (v.backBy - now > 1500) glideAllow(glidefx::LEAVE, now, 300);
        return request(view, kThird);
    }
    if (!view && now < v.backBy) return;
    if (view) request(view, v.was);
    v.ours = false, v.backBy = 0;
}

struct Flight {  // (script thread)
    bool on = false;
    ULONGLONG saidAt = 0;
    bool saidFed = false;
} g_flight;

// ---- the air camera keeps out of the world: the script thread's half, the only thread that may ask for a ray

// What a ray met: the map (ViceHook gives no entity for it), another vehicle, a person, or a thing standing about.
// (The game is asked which once for each one, and that is kept for two seconds.)
roomfx::Kind kindOf(Ent e, ULONGLONG now) {
    if (!e.valid()) return roomfx::MAP;
    static Ent known[4];
    static roomfx::Kind kinds[4];
    static int next;
    static ULONGLONG since;
    if (now - since > 2000) {
        since = now;
        for (Ent& k : known) k = Ent{};
    }
    for (int i = 0; i < 4; i++)
        if (known[i] == e) return kinds[i];
    roomfx::Kind kind = roomfx::OBJECT;
    pInit(0xA03313B33C26950Bull);  // ENTITY::IS_ENTITY_A_VEHICLE
    pPush(e.a), pPush(e.b);
    if ((pCall()[0] & 0xFFFFFFFFull) != 0) {
        kind = roomfx::VEHICLE;
    } else {
        pInit(0xD225B15A307E896Eull);  // ENTITY::IS_ENTITY_A_PED
        pPush(e.a), pPush(e.b);
        if ((pCall()[0] & 0xFFFFFFFFull) != 0) kind = roomfx::PED;
    }
    known[next] = e, kinds[next] = kind, next = (next + 1) % 4;
    return kind;
}

// The game's own ray from A to B, through everything of IGNORE's (the aircraft); glass stops it. KINDS: which of the
// game's kinds of thing it meets (-1: all).
roomfx::Hit rayIn(roomfx::Vec a, roomfx::Vec b, Ent ignore, ULONGLONG now, int kinds) {
    const Vector3 from{a.x, a.y, a.z, 0}, to{b.x, b.y, b.z, 0};
    RayHit hit{};
    const int got = pRaycast(&from, &to, kinds, ignore, 4, &hit);
    if (got == 0) return {};
    if (got != 1) return {roomfx::FAILED, 0, 0};
    const roomfx::Vec at{hit.pos.x, hit.pos.y, hit.pos.z};
    return {kindOf(hit.entity, now), roomfx::length(at - a), hit.entity.a ^ (hit.entity.b * 0x9E3779B97F4A7C15ull)};
}

struct AirScout {  // (script thread)
    roomfx::Scout scout;
    roomfx::Tally all;  // of this flight
    int64_t ticks = 0;  // the timer's, spent looking
    uint32_t had = 0;   // the camera's thread's last arm looked along
    ULONGLONG hadAt = 0;
    Peek atBody;
    uint8_t* body = nullptr;
} g_airScout;

void airLook(Ent craft, uint8_t* body, ULONGLONG now) {
    AirScout& r = g_airScout;
    if (!pRaycast || !g_airWalls.load(std::memory_order_relaxed)) return;
    if (body != r.body) r.body = body, r.atBody = Peek{}, r.scout.reset();
    while (g_airRigLock.test_and_set(std::memory_order_acquire)) {}
    const roomfx::Rig g = g_airRig;
    g_airRigLock.clear(std::memory_order_release);
    if (g.count == r.had) {  // (the camera's thread placed no frame since: there is no arm to look along)
        if (r.hadAt && now - r.hadAt > 1000) r.scout.reset(), r.hadAt = 0;
        return;
    }
    r.had = g.count, r.hadAt = now;
    Pose p;
    if (!peek(r.atBody, body + kBody, &p, sizeof(p)) || !sound(p)) return;
    const roomfx::Vec at{p.at.x + 32.f * float(p.at.sx), p.at.y + 32.f * float(p.at.sy), p.at.z};
    if (!r.scout.due(g, at, static_cast<uint32_t>(now))) return;
    const int64_t t0 = perfNow();
    const int kinds = g_airTune.kinds();
    const roomfx::Room found =
        r.scout.look(g, at, static_cast<uint32_t>(now), g_airTune.sizes(),
                     [craft, now, kinds](roomfx::Vec a, roomfx::Vec b) { return rayIn(a, b, craft, now, kinds); });
    r.ticks += perfNow() - t0;
    while (g_airRoomLock.test_and_set(std::memory_order_acquire)) {}
    g_airRoom = found;
    g_airRoomLock.clear(std::memory_order_release);
    const roomfx::Tally& t = r.scout.tally();
    r.all.looks += t.looks, r.all.rays += t.rays, r.all.failed += t.failed, r.all.map += t.map;
    r.all.vehicles += t.vehicles, r.all.objects += t.objects, r.all.people += t.people, r.all.posts += t.posts;
    r.all.nexts += t.nexts, r.all.early += t.early;
    r.scout.counted();
}

// What it found on this flight, and what it cost: for the log.
void airLooked() {
    AirScout& r = g_airScout;
    const uint32_t in = g_airIn.exchange(0, std::memory_order_relaxed);
    const float least = g_airLeast.exchange(1.f, std::memory_order_relaxed);
    if (r.all.looks) {
        char failed[64] = "";
        if (r.all.failed) snprintf(failed, sizeof(failed), "; %u of its %u rays couldn't run", r.all.failed, r.all.rays);
        log("the air camera and the world: %u looks of %.1f rays and %.1f us each; in its way on these: the map %u, a "
            "vehicle %u, a thing %u, people %u (never come in for), and %u a post that was looked past; the way to "
            "where its end will be was looked along on %u, and was the shorter on %u; the camera was in on %u frames, "
            "to %.0f%% of its arm at the least%s", r.all.looks, double(r.all.rays) / r.all.looks,
            double(r.ticks) * perfUs() / r.all.looks, r.all.map, r.all.vehicles, r.all.objects, r.all.people,
            r.all.posts, r.all.nexts, r.all.early, in, double(least) * 100, failed);
    }
    r.all.clear(), r.ticks = 0, r.scout.reset(), r.body = nullptr;
    while (g_airRoomLock.test_and_set(std::memory_order_acquire)) {}
    g_airRoom = roomfx::Room();
    g_airRoomLock.clear(std::memory_order_release);
}

// The flight is over: its numbers, for the log and for the mod.
void land() {
    if (!g_flight.on) return;
    // (the air camera is let go on the next frame drawn: from its picture to the game's own, glided over)
    const ULONGLONG now = GetTickCount64();
    if (g_share.load(std::memory_order_relaxed) > 0.05f) glideAllow(glidefx::EVEN, now, 400);
    g_glideLive.store(now + 2000, std::memory_order_relaxed);
    g_craft.store(nullptr, std::memory_order_release);
    g_flight.on = false;
    airLooked();
    const uint32_t frames = g_tally.frames.load(), placed = g_tally.by[PLACED].load();
    if (!frames) return;
    const double us = double(g_tally.ticks.load()) * perfUs() / frames, most = double(g_tally.most.load()) * perfUs();
    char rest[256] = "";
    size_t n = 0;
    for (int i = PLACED + 1; i < WHYS && n + 48 < sizeof(rest); i++)
        if (const uint32_t c = g_tally.by[i].load())
            n += static_cast<size_t>(snprintf(rest + n, sizeof(rest) - n, "%s%s %u", n ? ", " : "", kWhy[i],
                                              static_cast<unsigned>(c)));
    log("a flight of %u frames: the camera placed on %u of them, %.2f us a frame (the most %.1f, over 50 us: %u)%s%s%s",
        static_cast<unsigned>(frames), static_cast<unsigned>(placed), us, most,
        static_cast<unsigned>(g_tally.slow.load()), rest[0] ? "; not: " : "", rest, "");
    char json[480];
    snprintf(json, sizeof(json), "{\"frames\":%u,\"placed\":%u,\"us\":%.2f,\"most\":%.1f,\"slow\":%u,\"rest\":\"%s\"}",
             static_cast<unsigned>(frames), static_cast<unsigned>(placed), us, most,
             static_cast<unsigned>(g_tally.slow.load()), rest);
    pEmit(VF_EVENTS "landed", json);
}

void flyTick(ULONGLONG now) {
    const char* why = hookFrame();
    uint8_t* body = nullptr;
    Ent craft{};
    if (!why) {
        const Ent me = playerPed();
        craft = me.valid() ? vehicleOf(me) : Ent{};
        if (craft.valid() && driverOf(craft) == me) {
            auto find = reinterpret_cast<GuidToVehicleFn>(static_cast<uint8_t*>(pGameBase()) + kGuidToVehicle);
            body = static_cast<uint8_t*>(find(&craft));
        }
        g_first.store(body && firstPerson(), std::memory_order_relaxed);
    }
    if (body && !g_flight.on) {
        g_tally.clear(), g_flight.on = true, g_fed = g_flight.saidFed = false;
        g_airWaits.store(now + kLeadMostMs + 800, std::memory_order_relaxed);
        g_flights.fetch_add(1, std::memory_order_relaxed);
    }
    if (body) g_glideLive.store(now + 2000, std::memory_order_relaxed);  // (flying: the glide looks at the frames)
    if (!body) land();
    g_craftAt.store(now, std::memory_order_relaxed);
    g_craft.store(body, std::memory_order_release);
    if (body) airLook(craft, body, now);
    if (g_fed.load(std::memory_order_relaxed) && !g_flight.saidFed) {
        g_flight.saidFed = true;
        log("the game took the air camera's place as its own: stood down for this flight (tell the "
            "author: this build works differently from what is known)");
    }
    if (!g_say.load() || now - g_flight.saidAt < 500) return;
    g_flight.saidAt = now;
    char json[256];
    if (why) {
        snprintf(json, sizeof(json), "{\"ok\":false,\"why\":\"%s\"}", why);
    } else {
        const uint32_t frames = g_tally.frames.load();
        const int last = body ? g_lastWhy.load() : int(NO_CRAFT);
        snprintf(json, sizeof(json),
                 "{\"ok\":true,\"frames\":%u,\"placed\":%u,\"share\":%.2f,\"low\":%.2f,\"fast\":%.2f,\"speed\":%.1f,"
                 "\"us\":%.2f,\"most\":%.1f,\"why\":\"%s\"}", static_cast<unsigned>(frames),
                 static_cast<unsigned>(g_tally.by[PLACED].load()), double(g_share.load()), double(g_low.load()),
                 double(g_fast.load()), double(g_speed.load()),
                 frames ? double(g_tally.ticks.load()) * perfUs() / frames : 0.0, double(g_tally.most.load()) * perfUs(),
                 kWhy[last]);
    }
    pEmit(VF_EVENTS "flying", json);
}

// The hook out, and no thread of the game's left in this module's code. (The thunk stays, and jumps on.)
void unhook() {
    g_craft.store(nullptr, std::memory_order_release);
    g_glideLive.store(0, std::memory_order_release);
    g_glideOn.store(false, std::memory_order_release);
    if (!g_hookIn) return;
    g_hookIn = false;
    // Another mod may have led the call through itself since: then its way goes on through the thunk, and the call isn't
    // ours to put back. So the thunk itself lets go of this module too.
    if (!swapCall(static_cast<uint8_t*>(pGameBase()) + kManagerCall, g_callNow, g_callWas))
        log("another mod has the camera manager's call now: left as it is, and out of its way");
    __atomic_store_n(reinterpret_cast<uint8_t**>(g_thunk + kCellAt), g_thunk + kRetAt, __ATOMIC_SEQ_CST);
    for (int i = 0; i < 200 && g_inside.load() > 0; i++) Sleep(1);
    Sleep(30);
}
// Runs on the script thread just before a plugin reload unloads this module.
void onUnload() {
    int32_t mode;
    if (g_viewing.ours) if (uint8_t* const view = viewIn(mode)) request(view, g_viewing.was);
    unhook();
}

// The glide between views: the hand-off is led through this plugin as soon as the glide has frames to look at (he
// drives, with the glide switched on), and the log says once a minute what there was.
void glideTick(ULONGLONG now) {
    static ULONGLONG saidAt;
    static uint32_t saidBegun, saidLed;
    if (!(g_glideSeconds.load(std::memory_order_relaxed) > 0)) return;
    if (!g_hookIn && !g_hookWhy && now < g_glideLive.load(std::memory_order_relaxed)) hookFrame();
    const uint32_t begun = g_glideBegun.load(std::memory_order_relaxed), led = g_glideLed.load(std::memory_order_relaxed);
    if ((begun == saidBegun && led == saidLed) || now - saidAt < 60000) return;
    const uint32_t frames = g_glideFrames.exchange(0, std::memory_order_relaxed);
    const int64_t ticks = g_glideTicks.exchange(0, std::memory_order_relaxed);
    log("the glide between views: %u changes of view glided over, %u ways into first person (the last glide began "
        "%.1f m off); from one frame to the next the picture's going changed by %.1f m/s at the most over what the camera "
        "did itself, and its turning by %.0f degrees a second; %u frames looked at, %u of them written, %.2f us a frame",
        static_cast<unsigned>(begun - saidBegun), static_cast<unsigned>(led - saidLed),
        double(g_glideFar.load(std::memory_order_relaxed)), double(g_joltMost.exchange(0, std::memory_order_relaxed)),
        double(g_twistMost.exchange(0, std::memory_order_relaxed)), static_cast<unsigned>(frames),
        static_cast<unsigned>(g_glideWrote.exchange(0, std::memory_order_relaxed)),
        frames ? double(ticks) * perfUs() / frames : 0.0);
    saidAt = now, saidBegun = begun, saidLed = led;
}

// The record of the drift camera's last arrival (Trace), or of a change of view the picture jolted in, once the camera's
// thread has it whole: what the game's own picture did under it, and how the picture went, frame by frame. Each gets its
// lines; the frames themselves are said for the first kTraceSaid of either in a session, and once more in a while.
constexpr int kTraceSaid = 8;
void traceTick(ULONGLONG now) {
    static int saidOf[2];
    static ULONGLONG framesAtOf[2];
    if (g_trace.state.load(std::memory_order_acquire) != 2) return;
    const Trace& t = g_trace;
    const int after = t.rows - t.lead;
    float furthest = 0, most = 0, all = 0, jolt = 0, twist = 0, spin = 0;
    int long_ = 0, usual = 0;
    for (int i = t.lead; i < t.rows; i++) usual += t.row[i].ms;
    usual = after > 0 ? usual / after : 0;
    for (int i = t.lead; i < t.rows; i++) {
        const TraceRow& r = t.row[i];
        furthest = std::max(furthest, r.gap), most = std::max(most, r.step), spin = std::max(spin, r.spin);
        all = std::max(all, r.all), jolt = std::max(jolt, r.jolt), twist = std::max(twist, r.twist);
        if (usual && r.ms > 2 * usual) long_++;
    }
    static const char* const kEnds[] = {"the record was full first", "the game showed it by itself from then on",
                                        "that was as long as it is looked at", "the drift camera let go",
                                        "another picture came (a scene)", "the frames stopped coming"};
    char swap[96] = "", own[96] = "on none of them did the game show the drift camera's by itself";
    if (t.swap >= 0) snprintf(swap, sizeof(swap), " The game changed its follow camera under it on frame %d.", t.swap);
    if (t.own >= 0) snprintf(own, sizeof(own), "the game first showed the drift camera's by itself on frame %d", t.own);
    if (t.jolted)
        log("a change of view wasn't even: the picture was %.2f m from the new view and glides over in %.2f s",
            double(t.way), double(t.takes));
    else if (t.came)
        log("the drift camera came in whole: the picture was %.2f m from it and glides over in %.2f s (%.1f times the "
            "usual; the vehicle went %.1f m/s; the game's follow camera looked %.0f degrees from the picture).%s",
            double(t.way), double(t.takes), double(t.times), double(t.goes), double(t.off), swap);
    else
        log("the game changed its follow camera under the drift camera");
    if (!t.jolted)
        log("  on %d of the %d frames after, the game's own picture was not the drift camera's (%.2f m off at the most) "
            "and the drift camera's was put in; %s; %s", t.put, after, double(furthest), own, kEnds[std::clamp(t.end, 0, 5)]);
    log("  the picture went %.3f m and turned %.2f degrees a frame at the most; from one frame to the next its going "
        "changed by %.1f m/s at the most (by %.1f over what the camera did itself), and its turning by %.0f degrees a "
        "second; frames of %d ms, %d over twice that", double(most), double(spin), double(all), double(jolt), double(twist),
        usual, long_);
    int& said = saidOf[t.jolted];
    ULONGLONG& framesAt = framesAtOf[t.jolted];
    if (said < kTraceSaid || now - framesAt > 600000) {
        said++, framesAt = now;
        // (from kTraceLead frames before it, marked |, to the record's end: 24 frames a line; *: a glide began there; @:
        // a frame's length, where it is less than half the usual or more than one and a half times that)
        for (int from = 0; from < t.rows; from += 24) {
            char off[400], went[480];
            size_t a = 0, b = 0;
            bool looked = false;
            for (int i = from; i < std::min(t.rows, from + 24); i++) {
                const TraceRow& r = t.row[i];
                const char* const mark = i == t.lead ? "| " : "";
                if (r.gap < 0) a += snprintf(off + a, sizeof(off) - a, "%s- ", mark);
                else a += snprintf(off + a, sizeof(off) - a, "%s%.2f%s ", mark, double(r.gap), r.put ? "" : "="), looked = true;
                char took[12] = "";
                if (r.ms && (2 * r.ms < usual || 2 * r.ms > 3 * usual)) snprintf(took, sizeof(took), "@%u", unsigned(r.ms));
                b += snprintf(went + b, sizeof(went) - b, "%s%.3f/%.1f%s%s ", mark, double(r.step), double(r.spin), r.began ? "*" : "", took);
                if (a > sizeof(off) - 16 || b > sizeof(went) - 24) break;
            }
            const int first = from - t.lead, last = std::min(t.rows, from + 24) - t.lead - 1;
            if (looked)
                log("  frames %d to %d: the game's own picture off the drift camera's, metres (=: left as it came; -: not "
                    "looked at): %s", first, last, off);
            log("  frames %d to %d: how the picture went, metres/degrees a frame (*: a glide began; @: ms the frame took, where "
                "that isn't the usual): %s", first, last, went);
        }
    }
    g_trace.state.store(0, std::memory_order_release);
}

// The looks behind, for the log: how the picture turned, there and back.
void turnedTick(ULONGLONG now) {
    static int said;
    static ULONGLONG at;
    static const char* const kWhose[] = {"the drift camera", "the view from inside", "an aircraft's camera", "the game's own camera"};
    for (Turned& t : g_turned) {
        if (t.state.load(std::memory_order_acquire) != 2) continue;
        if (t.n && (said < 24 || now - at > 600000)) {
            said++, at = now;
            char all[96];
            size_t a = 0;
            for (int i = 0; i < t.n; i++) a += static_cast<size_t>(snprintf(all + a, sizeof(all) - a, "%s%.0f", i ? " " : "", double(t.after[i])));
            log("R3 %s, %s: the picture turned %s degrees, by each tenth of a second after; %.0f degrees a second at the "
                "most, and that changed by no more than %.0f from one frame to the next", &t == g_turned ? "let go of" : "held",
                kWhose[std::clamp(t.whose, 0, 3)], all, double(t.spin), double(t.twist));
        }
        t.state.store(0, std::memory_order_release);
    }
}

// One look at things; how long to wait for the next. The pause menu and the map hold the game's scripts, this one and the
// mod's: after a gap the mod gets a second to speak again before the flight counts as over, or the picture would jump to
// the game's and back each time.
DWORD scriptTick(ULONGLONG now) {
    static ULONGLONG was;
    static bool listening;
    if (g_flight.on && now - was > 400) g_stateAt.store(now, std::memory_order_relaxed);
    was = now;
    glideTick(now);
    traceTick(now), turnedTick(now);
    if (g_kind.load() && now - g_stateAt.load(std::memory_order_relaxed) < 1000) {
        if (!listening) {
            listening = true;
            for (const char* e : {"viceunleashed:chase", "viceshift:chase"}) pSubscribe(g_module, e, onDriftCam, nullptr);
        }
        flyTick(now);
        viewTick(now, g_flight.on);
        // (on the way into first person: every frame, to ask the game in time; and with something in the camera's way)
        return g_viewing.leading || g_viewing.waits || g_airScout.scout.room().arm < 1 ? 0 : 50;
    }
    land();
    viewTick(now, false);
    return g_viewing.ours ? 50 : 100;  // not flying: ten looks a second at one number
}

void scriptMain() {
    pSubscribe(g_module, VF_EVENTS "state", onState, nullptr);
    pSubscribe(g_module, VF_EVENTS "set", onSet, nullptr);
    pSubscribe(g_module, VF_EVENTS "hello", onHello, nullptr);
    if (pUnloadHandlerRegister) pUnloadHandlerRegister(g_module, onUnload);
    const uint32_t hv = pHookVersion ? pHookVersion() : 0;
    log(VF_WHAT " is loaded (%s, under ViceHook %u.%u.%u)", MG_VERSION_STR, static_cast<unsigned>((hv >> 16) & 0xFF),
        static_cast<unsigned>((hv >> 8) & 0xFF), static_cast<unsigned>(hv & 0xFF));
    sayHello();
    for (;;) pWait(scriptTick(GetTickCount64()));
}

bool resolve() {
    HMODULE vh = GetModuleHandleW(L"ViceHook.dll");
    if (!vh) return false;
    auto get = [&](const char* n) { return reinterpret_cast<void*>(GetProcAddress(vh, n)); };
    pLog = reinterpret_cast<LogLineFn>(get("logLine"));
    // (this module has a script already, the cars' and bikes': ViceHook has a call of its own for one more)
    pScriptRegister = reinterpret_cast<ScriptRegisterFn>(get("scriptRegisterAdditionalThread"));
    if (!pScriptRegister) pScriptRegister = reinterpret_cast<ScriptRegisterFn>(get("scriptRegister"));
    pScriptUnregister = reinterpret_cast<ScriptUnregisterFn>(get("scriptUnregister"));
    pWait = reinterpret_cast<ScriptWaitFn>(get("scriptWait"));
    pInit = reinterpret_cast<NativeInitFn>(get("nativeInit"));
    pPush = reinterpret_cast<NativePushFn>(get("nativePush64"));
    pCall = reinterpret_cast<NativeCallFn>(get("nativeCall"));
    pSubscribe = reinterpret_cast<EventSubscribeFn>(get("eventSubscribe"));
    pEmit = reinterpret_cast<EventEmitFn>(get("eventEmit"));
    pUnloadHandlerRegister = reinterpret_cast<UnloadHandlerRegisterFn>(get("unloadHandlerRegister"));
    pHookVersion = reinterpret_cast<HookVersionFn>(get("getHookVersion"));
    pGameBase = reinterpret_cast<GameBaseFn>(get("getGameBase"));
    pMemRead = reinterpret_cast<MemReadFn>(get("memRead"));
    pMemWrite = reinterpret_cast<MemWriteFn>(get("memWrite"));
    pGameVersion = reinterpret_cast<GameVersionFn>(get("getGameVersion"));
    pGameBuildName = reinterpret_cast<GameBuildNameFn>(get("getGameBuildName"));
    pRaycast = reinterpret_cast<RaycastFn>(get("raycast"));
    if (HMODULE k32 = GetModuleHandleW(L"kernel32.dll"))
        pPages = reinterpret_cast<PagesFn>(reinterpret_cast<void*>(GetProcAddress(k32, "K32QueryWorkingSetEx")));
    if (!pScriptRegister || !pWait || !pInit || !pPush || !pCall || !pSubscribe || !pEmit) {
        log("this ViceHook.dll lacks what the plugin needs (0.24.0 or newer): not started");
        return false;
    }
    return true;
}

}  // namespace

bool viceFlightAttach(HMODULE module) {
    g_module = module;
    if (!resolve()) return false;
    pScriptRegister(module, scriptMain);
    return true;
}

void viceFlightDetach() {
    unhook();  // in case the unload handler didn't run (an older ViceHook)
    if (pScriptUnregister) pScriptUnregister(g_module);
}

void viceGlideSet(float seconds) {
    const float s = std::isfinite(seconds) ? std::clamp(seconds, 0.f, 1.5f) : 0.f;
    const float was = g_glideSeconds.exchange(s, std::memory_order_relaxed);
    if ((s > 0) != (was > 0)) {
        if (s > 0) log("the glide between views is on: a change of view takes %.2f s", double(s));
        else log("the glide between views is off: a change of view is a cut, as it was");
    }
}
void viceRoomSet(bool on, const roomfx::Said& said) {
    g_airWalls.store(on, std::memory_order_relaxed);
    if (!g_airTune.set(said)) return;
    const roomfx::Sizes s = g_airTune.sizes();
    const roomfx::Pace p = g_airTune.pace();
    if (g_airTune.plain())
        log("the air camera at walls: its numbers are as built again");
    else
        log("the air camera at walls, as the mod says now: %.2f m off one in its way, a mast is up to %.2f m to each "
            "side, looking %.2f s ahead; in over %.3f s, a wait of %.2f s, out over %.2f s; the rays' kinds 0x%08X",
            double(s.skin), double(s.thin), double(s.lead), double(p.in), double(p.hold), double(p.out),
            static_cast<unsigned>(g_airTune.kinds()));
}
void viceGlideLive(unsigned ms) { g_glideLive.store(GetTickCount64() + ms, std::memory_order_relaxed); }
void viceChaseFrame(const ViceChaseFrame& f) {
    while (g_driftLock.test_and_set(std::memory_order_acquire)) {}
    g_drift.f = f;
    if (f.arrives) g_drift.arrival++;
    if (f.watch) g_drift.watch++;
    g_driftLock.clear(std::memory_order_release);
}
unsigned viceGlideSeen() {
    if (!(g_glideSeconds.load(std::memory_order_relaxed) > 0) ||
        GetTickCount64() - g_glideSeen.load(std::memory_order_relaxed) > 150)
        return 0;
    return g_glideHad.load(std::memory_order_relaxed);
}
void viceChaseShow(bool on) { g_showOn.store(on, std::memory_order_relaxed); }
void viceGlideAllow(int shape, unsigned ms) { glideAllow(shape, GetTickCount64(), ms); }
void viceGlideR3(bool down, bool kept, bool inside) {
    const bool flying = g_craft.load(std::memory_order_relaxed) != nullptr;
    if (down) g_r3Whose.store(kept ? 0 : inside ? 1 : flying ? 2 : 3, std::memory_order_relaxed);
    const uint32_t n = g_r3Edges.load(std::memory_order_relaxed);
    g_r3Edges.store(down ? (n + 1) | 1 : (n | 1) + 1, std::memory_order_release);
    if (kept || !(inside || flying)) return;
    g_flipAhead.store(!down, std::memory_order_relaxed);
    g_flipUntil.store(GetTickCount64() + kFlipMs, std::memory_order_release);
}
void viceGlideFlips(float behind, float ahead) {
    const auto held = [](float s) { return std::isfinite(s) && s > 0 ? std::clamp(s, 0.1f, 4.f) : 0.f; };
    g_flipSaid[0].store(held(behind), std::memory_order_relaxed), g_flipSaid[1].store(held(ahead), std::memory_order_relaxed);
}
bool viceGlideLead(void* vehicle) { return pInit && leadIn(static_cast<uint8_t*>(vehicle), GetTickCount64()); }
bool viceGlideAsks(unsigned long long since) { return leadAsks(GetTickCount64(), since); }
void viceGlideAsked(unsigned ms) { leadAsked(GetTickCount64(), ms); }
void viceGlideLeadOff() { leadOff(); }
