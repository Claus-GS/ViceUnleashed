// ViceUnleashed.asi: the native half of the ViceUnleashed mod for GTA VI, for ViceHook 0.24.0 or newer.
// Made from ViceShift.asi 1.6.0 (https://github.com/Claus-GS/ViceShift, MIT licence).
//
// The Lua mod (scripts\viceunleashed\main.lua) decides everything. This plugin does the two things a Lua mod can't:
//   1. A real rev limiter. It sets the car's own physics speed cap (vehicleHandlingSet with VH_HANDLING_SPEED_CAP),
//      so a car on the limiter gains no speed while the game's physics run as usual.
//   2. It keeps the shift buttons (Circle and Square by default) from the game while manual is on, so they don't
//      flash the headlights or open the door. It filters what the game reads from SDL_GetGamepadButton. The filter
//      sits after ViceHook's own hook there, so ViceHook (and the Lua mod) still see the buttons.
//
// Messages on ViceHook's event bus:
//   Lua -> plugin  "viceunleashed:state"  {"cap": m/s or 0, "hide": SDL_GamepadButton bits}, a few times a second and
//                                        on every change. When they stop (the game paused, the mod off or failed),
//                                        the buttons come back after 0.4 s and the cap after 1 s.
//   Lua -> plugin  "viceunleashed:hello"  {} : asks for the next message.
//   plugin -> Lua  "viceunleashed:plugin" {"version": 2, "build": "1.3.0", "hooked": bool, "family": true when Vice
//                  Shift's plugin or Vice Throttle's is loaded too, and the buttons are left to that one,
//                  "pad": 0 none yet, 1 Xbox, 2 PlayStation, 3 another, "gradient": bool, "styled": bool: what this
//                  ViceHook can draw}, asked for, and on a change.
//   plugin -> Lua  "viceunleashed:cap_refused" {} : ViceHook couldn't set this car's speed cap.
//
//   3. With "native": 1 in "viceunleashed:state" (the mod's native_gears switch), the game's OWN gearbox: the player's car
//      keeps its own gears, and "gear": n (1 = first forward gear, 0 = none) holds the n-th of them. It hooks the
//      game's gearbox update (game build 1.0.2.1 only: the executable's timestamp or name as ViceHook gives them,
//      and the update's first bytes, are checked first) and, for the player's gearbox only, narrows the gears the
//      game may pick to the held one for that one call.
//      The facts about the game (where the update is, its arguments, the fields, the way from a car to its gearbox)
//      are Manual 6's research (github.com/jackonick/Manual-6) and vise-manuals' notes; the code here is our own.
//   plugin -> Lua  "viceunleashed:gearbox" {"ok": true, "count": forward gears, "gear": engaged forward gear, "rpm": 0..1}
//                                       about ten times a second while the player drives with "native" on;
//                  {"ok": false, "why": "..."} when it can't (another game build, no gearbox found for this car).
//
//   4. The in-car view (the mod's cam_inside switch): the game's own first-person camera while the player drives, with
//      the driver's head leaning and looking into the slide as Assetto Corsa's NeckFX does (neckfx.h). It works on the
//      camera the game has just worked out, on every frame it draws: no script camera, nothing to blend or switch.
//      Nothing of it is in the game until the mod asks for it. The facts about the game (the camera's last step, its
//      fields, the view's component) are fp-drivecam's (github.com/reqlay/fp-drivecam), FirstPersonRealism's
//      (github.com/watafoki/FirstPersonRealism) and ViceHook's own (camview.cpp), all MIT; the code here is our own.
//   5. The pause menu and the map hold the game's scripts, so ViceHook runs no mod while one is up and goes on showing
//      the last picture a mod drew: the mod's menu or gear panel lay over them. A mod can only take its picture away
//      before such a screen comes. So while the mod has something on screen ("viceunleashed:shown" says so), a press of
//      Options (the pause menu), Share (the map) or the touchpad is held back from the game until the mod says its
//      picture is gone, which takes a frame or two, and never longer than a quarter of a second. A press let go
//      meanwhile still reaches the game, as a tap. A button the game already has stays the game's.
//   Lua -> plugin  "viceunleashed:shown"  {"on": 1 = the mod drew something this frame}, on every change and five times a
//                                      second or so while on. Not gone by after 0.4 s of silence.
//   plugin -> Lua  "viceunleashed:hold"   {"buttons": SDL_GamepadButton bits} : a press is being held back.
//
//   Lua -> plugin  "viceunleashed:neck"   {"in": 1 = first person wanted, "look": 1 = the head may turn (0 while the player
//                                      aims), and NeckFX's options, 0 = off: "slide", "track",
//                                      "steer" (how much of each it follows), "far" (metres the road look goes ahead)},
//                                      five times a second while it is wanted.
//   plugin -> Lua  "viceunleashed:view"   {"ok": true, "first": is the game in first person} five times a second, or
//                                      {"ok": false, "why": "..."} when it can't.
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

#include "chasefx.h"
#include "glidefx.h"
#include "flight/ViceFlight.h"
#include "steer/ViceSteer.h"
#include "neckfx.h"
#include "orbitfx.h"  // the player's own look round the vehicle, and his aim
#include "riderfx.h"
#include "roomfx.h"
#include "version.h"

namespace {

#pragma pack(push, 1)
struct Ent {  // a script entity: two 8-byte cells in GTA VI
    uint64_t a, b;
    bool valid() const { return a || b; }
    bool operator==(const Ent& o) const { return a == o.a && b == o.b; }
    bool operator!=(const Ent& o) const { return !(*this == o); }
};
#pragma pack(pop)
static_assert(sizeof(Ent) == 16, "a script entity is 16 bytes");

using ScriptRegisterFn = void (*)(HMODULE, void (*)());
using ScriptUnregisterFn = void (*)(HMODULE);
using ScriptWaitFn = void (*)(DWORD);
using NativeInitFn = void (*)(uint64_t);
using NativePushFn = void (*)(uint64_t);
using NativeCallFn = uint64_t* (*)();
using HandlingSetFn = BOOL (*)(Ent, uint32_t, float);
using HandlingResetFn = void (*)(Ent);
using EventHandler = void (*)(const char*, const char*, void*);
using EventSubscribeFn = int (*)(HMODULE, const char*, EventHandler, void*);
using EventEmitFn = BOOL (*)(const char*, const char*);
using LogLineFn = void (*)(const char*);
using UnloadHandlerRegisterFn = void (*)(HMODULE, void (*)());
using HookVersionFn = uint32_t (*)();
using PadKindFn = int (*)();  // (ViceHook 0.12)
using GameBaseFn = void* (*)();
using MemReadFn = BOOL (*)(const void*, void*, size_t);
using MemWriteFn = BOOL (*)(void*, const void*, size_t);
using HookInstallFn = int (*)(HMODULE, void*, void*, void**, const void*, int);
using HookRemoveFn = BOOL (*)(int);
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
HandlingSetFn pHandlingSet;
HandlingResetFn pHandlingReset;
EventSubscribeFn pSubscribe;
EventEmitFn pEmit;
LogLineFn pLog;
UnloadHandlerRegisterFn pUnloadHandlerRegister;
PadKindFn pPadKind;
HookVersionFn pHookVersion;
GameBaseFn pGameBase;
MemReadFn pMemRead;
MemWriteFn pMemWrite;
HookInstallFn pHookInstall;
HookRemoveFn pHookRemove;
GameVersionFn pGameVersion;
GameBuildNameFn pGameBuildName;
RaycastFn pRaycast;  // (since ViceHook 0.32.0; null: the drift camera doesn't look for walls)

HMODULE g_module;
constexpr uint32_t kSpeedCap = 0x03F0E258u;  // VH_HANDLING_SPEED_CAP (ViceHook 0.24.0)
constexpr int kProtocol = 2;                 // the version in "viceunleashed:plugin"

void log(const char* fmt, ...) {
    if (!pLog) return;
    char line[512] = "ViceUnleashed.asi: ";
    const size_t n = strlen(line);
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(line + n, sizeof(line) - n, fmt, ap);
    va_end(ap);
    pLog(line);
}

// ---- the game's memory, read on every frame -------------------------------------------------------------------------
// ViceHook's guarded read (memRead) asks Windows about the pages on every call: a system call or two, and where the
// game keeps its things (regions of gigabytes) that can take up to a millisecond. Six of them on every frame were the
// frame rate: his report, Dec 23, 2:49 AM ("with the frame by frame chase cam, I lose about 20 FPS"), and his log
// (41 frames a second against 45 with the two cameras, the mod's own time the same; ViceHook: "plugin ViceUnleashed.asi
// takes 5.0 ms a frame").
// (ViceHook 0.31.0 asks Windows the quick way, 0.35 us by its notes; his is 0.24.0, and the release has to be good
// on any.)
// So a place in this code that reads the same block on every frame asks Windows itself, the quick way: are these one
// or two pages in the working set (so there, touched, no guard page) and readable (K32QueryWorkingSetEx, about the
// pages alone: under a microsecond). Yes: the block is copied as it is. No, or not known (a large page, a page not
// touched yet, a Windows without the call): ViceHook's guarded read, the long way, and its yes stands for that place
// and those pages for kPeekMs (each place a little apart from the others, kPeekApart, so that no frame waits for
// several). What the guarded read is for stays: memory that isn't there is never read. The car is the one thing a
// camera reads that the game can take away while the script thread is held: see carVouched().
// The one camera first, then the in-car view's frame and the game's own gearbox, which asked on every frame and ten
// times a second (his word, Dec 23, 3:08 AM: "it also has to be done for the neck effects once it's figured out and
// fixed for Chase Cam").
constexpr ULONGLONG kPeekMs = 2000, kPeekApart = 170;
struct Peek {  // one place in this code that reads; one thread at a time
    uintptr_t first = 0, last = 0;  // the pages found readable
    ULONGLONG at = 0;               // and when
};

// Time spent at a place, summed by the thread that spends it; read and emptied by the script thread for the mod's
// developer page and log (the timer's own ticks: 100 ns on Windows).
int64_t g_perfHz = 0;
inline int64_t perfNow() {
    LARGE_INTEGER t;
    QueryPerformanceCounter(&t);
    return t.QuadPart;
}
struct Spent {
    std::atomic<int64_t> sum{0}, most{0};
    std::atomic<uint32_t> n{0};
    void add(int64_t t) {
        sum.fetch_add(t, std::memory_order_relaxed), n.fetch_add(1, std::memory_order_relaxed);
        int64_t m = most.load(std::memory_order_relaxed);
        while (t > m && !most.compare_exchange_weak(m, t, std::memory_order_relaxed)) {}
    }
    // microseconds: the average and the most since the last call, and how many
    void take(double* avg, double* top, uint32_t* count) {
        const uint32_t c = n.exchange(0, std::memory_order_relaxed);
        const int64_t s = sum.exchange(0, std::memory_order_relaxed), m = most.exchange(0, std::memory_order_relaxed);
        if (g_perfHz <= 0) {
            LARGE_INTEGER f;
            if (QueryPerformanceFrequency(&f)) g_perfHz = f.QuadPart;
        }
        const double us = g_perfHz > 0 ? 1e6 / double(g_perfHz) : 0.0;
        *avg = c ? double(s) * us / double(c) : 0.0, *top = double(m) * us, *count = c;
    }
};
Spent g_spentGuard, g_spentQuick, g_spentCamera, g_spentScript;  // ViceHook's guarded reads, the quick page questions,
                                                                 // the cameras' work on a frame, the script's tick

// Windows' quick question about pages, from kernel32 by name (Windows 7 on); without it everything goes the long way.
using PagesFn = BOOL (WINAPI*)(HANDLE, PVOID, DWORD);
PagesFn pPages;
constexpr DWORD kReadable = PAGE_READONLY | PAGE_READWRITE | PAGE_WRITECOPY | PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE |
                            PAGE_EXECUTE_WRITECOPY;
// Pages FIRST to LAST are in the working set and readable, as far as Windows says now. A guard, no-access, free or
// never touched page is never in the working set; a large page is left to the long way, as ViceHook leaves it.
bool pagesThere(uintptr_t first, uintptr_t last) {
    if (!pPages || last - first > 1) return false;  // (what is read here is well under a page: one page or two)
    PSAPI_WORKING_SET_EX_INFORMATION ws[2];
    memset(ws, 0, sizeof(ws));
    const DWORD count = static_cast<DWORD>(last - first + 1);
    for (DWORD i = 0; i < count; i++) ws[i].VirtualAddress = reinterpret_cast<void*>((first + i) << 12);
    const int64_t t0 = perfNow();
    const BOOL ok = pPages(GetCurrentProcess(), ws, count * static_cast<DWORD>(sizeof(ws[0])));
    g_spentQuick.add(perfNow() - t0);
    if (!ok) return false;
    for (DWORD i = 0; i < count; i++) {
        const auto& v = ws[i].VirtualAttributes;
        const DWORD protection = static_cast<DWORD>(v.Win32Protection);
        if (!v.Valid || v.LargePage || v.Bad || !(protection & kReadable) || (protection & (PAGE_GUARD | PAGE_NOACCESS)))
            return false;
    }
    return true;
}

// ViceHook's guarded read, its time counted
bool ask(const void* from, void* out, size_t n) {
    const int64_t t0 = perfNow();
    const bool ok = pMemRead(from, out, n);
    g_spentGuard.add(perfNow() - t0);
    return ok;
}
bool peek(Peek& k, const void* from, void* out, size_t n) {
    const auto a = reinterpret_cast<uintptr_t>(from);
    if (a < 0x10000 || !n || a + n < a) return false;
    const uintptr_t first = a >> 12, last = (a + n - 1) >> 12;
    const ULONGLONG now = GetTickCount64();
    // (the long way's yes: each place asks again at its own pace, so that no frame has to wait for several of them)
    const ULONGLONG every = kPeekMs + kPeekApart * ((reinterpret_cast<uintptr_t>(&k) / sizeof(Peek)) % 8);
    if ((first == k.first && last == k.last && now - k.at < every) || pagesThere(first, last)) {
        memcpy(out, from, n);
        return true;
    }
    const bool ok = ask(from, out, n);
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
Ent driverOf(Ent car) {
    pInit(0x8F49AC9944BF22DDull);  // VEHICLE::GET_PED_IN_VEHICLE_SEAT, seat -1
    pPush(car.a), pPush(car.b), pPush(0xFFFFFFFFull);
    const uint64_t* r = pCall();
    return Ent{r[0], r[1]};
}
bool exists(Ent e) {
    pInit(0xD1F0E9882BD42914ull);  // ENTITY::DOES_ENTITY_EXIST
    pPush(e.a), pPush(e.b);
    return (pCall()[0] & 0xFFFFFFFFull) != 0;
}

// ---- what the Lua mod asked for. Written on the script thread, read by the game's input threads too.

std::atomic<float> g_cap{0.f};          // m/s, 0 = none
std::atomic<uint32_t> g_hide{0};        // SDL_GamepadButton bits
std::atomic<ULONGLONG> g_stateAt{0};    // when the mod last said so (GetTickCount64)
std::atomic<bool> g_native{false};      // the game's own gearbox wanted
std::atomic<int> g_holdGear{0};         // its forward gear to hold, 1 up; 0 = the game's own choice

// ---- keeping buttons from the game: SDL_GetGamepadButton
//
// ViceHook hooks SDL_GetGamepadButton with MinHook, which puts a 5-byte jump (E9 rel32) at its start. This plugin
// points that jump at a small relay of its own, which jumps to hkButton, and hkButton calls where the jump went
// before (ViceHook's detour). The change is one atomic 8-byte compare-and-swap, so a thread running through the jump
// at that moment sees either the old target or the new one. Every two seconds the plugin looks again: if ViceHook
// hooked a new SDL3.dll, or took its hook off, the jump isn't ours any more and the plugin hooks again.

using SdlButtonFn = bool (*)(void*, int);
std::atomic<SdlButtonFn> g_next{nullptr};  // where the jump went before us: ViceHook's detour
uint8_t* g_target;                         // SDL_GetGamepadButton
HMODULE g_sdl;                             // the SDL3.dll it's in
uint64_t g_oldHead;                        // its first 8 bytes before us
uint64_t g_newHead;                        // and with our jump
uint8_t* g_relay;                          // the relay page; kept for the life of the process
std::atomic<bool> g_hooked{false};

bool hiding(int button) {
    if (button < 0 || button > 31) return false;
    if (!(g_hide.load(std::memory_order_relaxed) & (1u << button))) return false;
    return GetTickCount64() - g_stateAt.load(std::memory_order_relaxed) < 400;
}

// ---- the pause menu and the map: their buttons held back until the mod's picture is off the screen
//
// A gated button is the game's at once (PASS) unless the mod has something on screen when it goes down. Then the
// game doesn't get it (HELD) until the mod says its picture is gone, or stops talking, or kGateMaxMs are over. From
// then it is the game's while it is down (PASS), or for kTapMs when it was let go meanwhile (TAP), so a short tap
// still opens the screen. A button that is PASS stays so until it is let go: one the game already has (the press
// that closed the pause menu, still down as the mod draws again) is never taken away and handed back.
constexpr uint32_t kGated = (1u << 4) | (1u << 6) | (1u << 20);  // Share, Options, the touchpad
constexpr ULONGLONG kGateMaxMs = 250;
constexpr ULONGLONG kTapMs = 100;
enum : int { GATE_IDLE, GATE_PASS, GATE_HELD, GATE_TAP };
struct Gate {
    std::atomic<int> state{GATE_IDLE};
    std::atomic<ULONGLONG> at{0};  // HELD: since when. TAP: until when
};
Gate g_gate[32];
std::atomic<bool> g_shown{false};       // the mod has something on screen
std::atomic<ULONGLONG> g_shownAt{0};    // when it last said so (GetTickCount64)
std::atomic<uint32_t> g_gateAsk{0};     // buttons held back that the mod hasn't been told of yet
std::atomic<uint32_t> g_gateHeld{0};    // presses held back and then given to the game, so far
std::atomic<uint32_t> g_gateLate{0};    // of them, those the mod didn't answer in time
std::atomic<uint32_t> g_gateWaited{0};  // ms the last one was held back

bool gateArmed(ULONGLONG now) {
    return g_shown.load(std::memory_order_relaxed) && now - g_shownAt.load(std::memory_order_relaxed) < 400;
}

// What the game gets for a gated button that reads DOWN (or up) now.
bool gate(int button, bool down, ULONGLONG now) {
    Gate& g = g_gate[button];
    switch (g.state.load(std::memory_order_relaxed)) {
    case GATE_PASS:
        if (!down) g.state.store(GATE_IDLE, std::memory_order_relaxed);
        return down;
    case GATE_HELD: {
        const ULONGLONG waited = now - g.at.load(std::memory_order_relaxed);
        const bool armed = gateArmed(now);
        if (armed && waited < kGateMaxMs) return false;
        g_gateWaited.store(static_cast<uint32_t>(waited), std::memory_order_relaxed);
        g_gateHeld.fetch_add(1, std::memory_order_relaxed);
        if (armed) g_gateLate.fetch_add(1, std::memory_order_relaxed);
        if (!down) g.at.store(now + kTapMs, std::memory_order_relaxed);
        g.state.store(down ? GATE_PASS : GATE_TAP, std::memory_order_relaxed);
        return true;
    }
    case GATE_TAP:
        if (now < g.at.load(std::memory_order_relaxed)) return true;
        g.state.store(down ? GATE_PASS : GATE_IDLE, std::memory_order_relaxed);
        return down;
    default:
        if (!down) return false;
        if (!gateArmed(now)) {
            g.state.store(GATE_PASS, std::memory_order_relaxed);
            return true;
        }
        g.at.store(now, std::memory_order_relaxed);
        g.state.store(GATE_HELD, std::memory_order_relaxed);
        g_gateAsk.fetch_or(1u << button, std::memory_order_relaxed);
        return false;
    }
}

// ---- the menu's pair pressed at once: its arrow held back for a moment
//
// R1 + D-pad up opens the mod's menu, and D-pad up alone is the game's phone. With R1 down first the mod keeps the
// arrow from the game in time. Pressed together the arrow is often the first by a few hundredths of a second, and the
// phone was out before R1 was down. So while the mod says so ("wait" the arrow's bit, "with" the rest of the pair) a
// fresh press of the arrow is held back for kPairMs. The rest of the pair down by then: the press is the mod's until
// it is let go (MINE). Not: it is the game's, late by that much, or at once as a tap when it is let go sooner.
constexpr ULONGLONG kPairMs = 150;
enum : int { PAIR_IDLE, PAIR_PASS, PAIR_HELD, PAIR_TAP, PAIR_MINE };
std::atomic<uint32_t> g_wait{0}, g_waitWith{0};  // SDL_GamepadButton bits
std::atomic<int> g_pair{PAIR_IDLE};
std::atomic<int> g_pairButton{-1};
std::atomic<void*> g_pairPad{nullptr};  // the pad it is pressed on
std::atomic<ULONGLONG> g_pairAt{0};     // HELD: since when. TAP: until when

bool pairArmed(int button, ULONGLONG now) {
    return (g_wait.load(std::memory_order_relaxed) & (1u << button)) &&
           now - g_stateAt.load(std::memory_order_relaxed) < 400;
}
bool pairRest(SdlButtonFn next, void* pad) {
    const uint32_t with = g_waitWith.load(std::memory_order_relaxed);
    for (int b = 0; b < 32; b++)
        if ((with & (1u << b)) && !next(pad, b)) return false;
    return with != 0;
}
// What the game gets for BUTTON, a D-pad arrow, that reads DOWN (or up) on PAD now.
bool pairGate(SdlButtonFn next, void* pad, int button, bool down, ULONGLONG now) {
    const auto to = [](int state) { g_pair.store(state, std::memory_order_relaxed); };
    const int state = g_pair.load(std::memory_order_relaxed);
    if (state == PAIR_IDLE) {
        if (!down || !pairArmed(button, now)) {
            if (down) g_pairButton.store(button), g_pairPad.store(pad), to(PAIR_PASS);
            return down;
        }
        g_pairButton.store(button), g_pairPad.store(pad), g_pairAt.store(now);
        to(pairRest(next, pad) ? PAIR_MINE : PAIR_HELD);
        return false;
    }
    if (g_pairButton.load() != button || g_pairPad.load() != pad) return down;
    switch (state) {
    case PAIR_HELD:
        if (down && pairRest(next, pad)) return to(PAIR_MINE), false;
        if (!down) return g_pairAt.store(now + kTapMs), to(PAIR_TAP), true;
        if (pairArmed(button, now) && now - g_pairAt.load() < kPairMs) return false;
        return to(PAIR_PASS), true;
    case PAIR_TAP:
        if (now < g_pairAt.load()) return true;
        return to(down ? PAIR_PASS : PAIR_IDLE), down;
    case PAIR_MINE:
        if (!down) to(PAIR_IDLE);
        return false;
    default:
        if (!down) to(PAIR_IDLE);
        return down;
    }
}

// What the game read, for ViceHook.log: each button's reads, and the reads where a held button was kept from it.
std::atomic<uint32_t> g_reads[32];
std::atomic<uint32_t> g_kept[32];

constexpr int kR3 = 8;
void r3Seen(void* pad, bool down, bool kept);  // (further down)

bool hkButton(void* pad, int button) {
    const SdlButtonFn next = g_next.load(std::memory_order_acquire);
    const bool down = next ? next(pad, button) : false;
    if (button < 0 || button > 31) return down;
    g_reads[button].fetch_add(1, std::memory_order_relaxed);
    const bool arrow = button >= 11 && button <= 14, hidden = down && hiding(button);
    if (button == kR3) r3Seen(pad, down, hidden);
    if (hidden) {
        // (the mod has it already: held back for the pair no longer, and no tap when it is let go)
        if (arrow && g_pair.load() == PAIR_HELD && g_pairButton.load() == button) g_pair.store(PAIR_MINE);
        g_kept[button].fetch_add(1, std::memory_order_relaxed);
        return false;
    }
    if (arrow && next) return pairGate(next, pad, button, down, GetTickCount64());
    if (kGated & (1u << button)) return gate(button, down, GetTickCount64());
    return down;
}

const char* buttonName(int b) {
    static const char* const names[] = {"Cross", "Circle", "Square", "Triangle", "Share", "PS", "Options", "L3", "R3",
                                        "L1", "R1", "D-pad up", "D-pad down", "D-pad left", "D-pad right"};
    return b >= 0 && b < 15 ? names[b] : b == 20 ? "the touchpad" : "a button";
}

// On the script thread, every frame: tells the mod of a press being held back, and ViceHook.log of the first one
// that was held back and of the first few the mod didn't answer in time.
void gateTick() {
    static uint32_t late;
    static bool said;
    if (const uint32_t ask = g_gateAsk.exchange(0, std::memory_order_relaxed)) {
        char json[48];
        snprintf(json, sizeof(json), "{\"buttons\":%u}", static_cast<unsigned>(ask));
        if (pEmit) pEmit("viceunleashed:hold", json);
    }
    const unsigned waited = static_cast<unsigned>(g_gateWaited.load(std::memory_order_relaxed));
    const uint32_t l = g_gateLate.load(std::memory_order_relaxed);
    if (l != late) {
        late = l;
        if (l <= 5)
            log("a pause or map press went to the game after %u ms with the mod's picture still up: the mod didn't "
                "answer in time",
                waited);
    } else if (!said && g_gateHeld.load(std::memory_order_relaxed) > l) {
        said = true;
        log("a pause or map press was held back %u ms, until the mod's menu and panels were off the screen", waited);
    }
}

// Once a second: says in ViceHook.log that the game reads the pad here, the first time each hidden button was
// pressed and kept from the game, and when the game doesn't read a button that should be hidden.
void reportReads(ULONGLONG now) {
    static ULONGLONG at, hiddenMs;
    static uint32_t reads[32], kept[32];
    static bool saidReads, saidKept[32], saidMissing;
    if (now - at < 1000) return;
    const ULONGLONG span = at ? now - at : 0;
    at = now;
    const uint32_t mask = now - g_stateAt.load(std::memory_order_relaxed) < 400 ? g_hide.load() : 0u;
    uint32_t total = 0, hiddenReads = 0;
    for (int b = 0; b < 32; b++) {
        const uint32_t r = g_reads[b].load(std::memory_order_relaxed), k = g_kept[b].load(std::memory_order_relaxed);
        const uint32_t dr = r - reads[b], dk = k - kept[b];
        reads[b] = r, kept[b] = k;
        total += dr;
        if (mask & (1u << b)) hiddenReads += dr;
        if (dk && !saidKept[b]) {
            saidKept[b] = true;
            log("%s pressed: kept from the game (it read %s %u times in the last second)", buttonName(b),
                buttonName(b), dr);
        }
    }
    if (!span) return;
    // the totals for the buttons being hidden, for the Lua mod: it compares them with the presses it saw
    static ULONGLONG emitAt;
    if (mask && now - emitAt >= 2000 && pEmit) {
        emitAt = now;
        uint32_t r = 0, k = 0;
        for (int b = 0; b < 32; b++)
            if (mask & (1u << b)) r += reads[b], k += kept[b];
        char json[64];
        snprintf(json, sizeof(json), "{\"reads\":%u,\"kept\":%u}", r, k);
        pEmit("viceunleashed:buttons", json);
    }
    if (total && !saidReads) {
        saidReads = true;
        log("the game reads the pad through SDL_GetGamepadButton, about %u times a second",
            static_cast<unsigned>(total * 1000ull / span));
    }
    if (mask && g_hooked.load()) {
        hiddenMs = hiddenReads ? 0 : hiddenMs + span;
        if (hiddenMs > 15000 && !saidMissing) {
            saidMissing = true;
            log("for 15 s the game hasn't read the hidden buttons through SDL_GetGamepadButton: it reads them some "
                "other way here, so they can't be kept from it");
        }
    }
}

// Can a 5-byte jump or call at FROM go to P?
bool inReach(const uint8_t* from, const uint8_t* p) {
    const intptr_t d = reinterpret_cast<intptr_t>(p) - reinterpret_cast<intptr_t>(from + 5);
    return d < INT32_MAX - 64 && d > INT32_MIN + 64;
}

// A page of its own within 2 GB of TARGET with the N bytes of CODE in it, ready to run. Null when there is none free.
uint8_t* codeNear(const uint8_t* target, const uint8_t* code, size_t n) {
    SYSTEM_INFO si;
    GetSystemInfo(&si);
    const uintptr_t gran = si.dwAllocationGranularity;
    const uintptr_t base = reinterpret_cast<uintptr_t>(target) & ~(gran - 1);
    for (uintptr_t i = 1; i < 0x7000; i++) {
        for (int side = 0; side < 2; side++) {
            const uintptr_t at = side ? base + i * gran : base - i * gran;
            if (side == 0 && at > base) continue;  // wrapped below zero
            auto* p = static_cast<uint8_t*>(
                VirtualAlloc(reinterpret_cast<void*>(at), n, MEM_RESERVE | MEM_COMMIT, PAGE_EXECUTE_READWRITE));
            if (!p) continue;
            if (!inReach(target, p)) {
                VirtualFree(p, 0, MEM_RELEASE);
                continue;
            }
            memcpy(p, code, n);
            DWORD was;
            VirtualProtect(p, n, PAGE_EXECUTE_READ, &was);
            FlushInstructionCache(GetCurrentProcess(), p, n);
            return p;
        }
    }
    return nullptr;
}

// A page within 2 GB of TARGET with a jump to hkButton in it, for a 5-byte jump at TARGET to reach. The one made
// before is used again while it is in reach.
uint8_t* relayNear(uint8_t* target) {
    if (g_relay && inReach(target, g_relay)) return g_relay;
    uint8_t code[14] = {0xFF, 0x25};  // jmp [rip+0]
    const uint64_t abs = reinterpret_cast<uint64_t>(&hkButton);
    memcpy(code + 6, &abs, 8);
    uint8_t* p = codeNear(target, code, sizeof(code));
    if (p) g_relay = p;
    return p;
}

// The relay's address, changed: it lies in one cache line, so a read on its way through sees the old or the new one.
void pointRelay(uint64_t to) {
    DWORD was;
    if (!g_relay || !to || !VirtualProtect(g_relay, 14, PAGE_EXECUTE_READWRITE, &was)) return;
    __atomic_store_n(reinterpret_cast<uint64_t*>(g_relay + 6), to, __ATOMIC_RELEASE);
    DWORD tmp;
    VirtualProtect(g_relay, 14, was, &tmp);
    FlushInstructionCache(GetCurrentProcess(), g_relay, 14);
}

bool swapHead(uint8_t* fn, uint64_t want, uint64_t have) {
    DWORD was;
    if (!VirtualProtect(fn, 8, PAGE_EXECUTE_READWRITE, &was)) return false;
    const LONG64 seen = InterlockedCompareExchange64(reinterpret_cast<volatile LONG64*>(fn), static_cast<LONG64>(want),
                                                     static_cast<LONG64>(have));
    DWORD tmp;
    VirtualProtect(fn, 8, was, &tmp);
    FlushInstructionCache(GetCurrentProcess(), fn, 8);
    return static_cast<uint64_t>(seen) == have;
}

// ---- Vice Shift's plugin and this mod's own under its old name (Vice Throttle)
//
// Those two hook SDL_GetGamepadButton the way this plugin does, and take the jump back whenever it isn't theirs. Two
// such plugins that both do that end up each calling the other for ever, and the game goes down with a full stack.
// So with one of them there this plugin never goes in front: it doesn't hook, or stays where it is, behind. (The
// scripts say on the screen which mod to take out.)

bool familyName(const wchar_t* path) {
    const wchar_t* base = path;
    for (const wchar_t* p = path; *p; p++)
        if (*p == L'\\' || *p == L'/') base = p + 1;
    for (const wchar_t* want : {L"viceshift", L"vicethrottle"})
        for (const wchar_t* p = base; *p; p++) {
            size_t i = 0;
            while (want[i] && (p[i] >= L'A' && p[i] <= L'Z' ? p[i] + 32 : p[i]) == want[i]) i++;
            if (!want[i]) return true;
        }
    return false;
}

// Is one of them loaded, or is it its code that the jump leads to? AT: where the jump goes. A relay is "jmp [rip+0]"
// with an address after it; one with ViceWheelie's mark at +16 has the address after its own filter at +24.
bool familyThere(const uint8_t* at) {
    if (GetModuleHandleW(L"ViceShift.asi") || GetModuleHandleW(L"ViceThrottle.asi")) return true;
    for (int hop = 0; hop < 8 && at; hop++) {
        HMODULE m = nullptr;
        if (GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                               reinterpret_cast<const wchar_t*>(at), &m) && m) {
            wchar_t path[512];
            const DWORD n = GetModuleFileNameW(m, path, 511);
            path[n < 511 ? n : 511] = 0;
            return n && familyName(path);
        }
        if (memcmp(at, "\xFF\x25\0\0\0\0", 6) != 0) return false;
        const bool marked = memcmp(at + 16, "ViceRly1", 8) == 0;
        memcpy(&at, at + (marked ? 24 : 6), 8);
    }
    return false;
}
std::atomic<bool> g_family{false};  // one of them is there: said in the hello
bool g_behind;  // one of them hooked over this plugin, which stays in the line behind it

enum HookResult { HOOK_DONE, HOOK_WAIT, HOOK_NO };

// Only over a 5-byte jump that is already there (ViceHook's hook), and only with one atomic 8-byte write.
HookResult tryHook() {
    HMODULE sdl = GetModuleHandleW(L"SDL3.dll");
    if (!sdl) return HOOK_WAIT;  // the runner hasn't loaded SDL 3 (yet)
    auto* fn = reinterpret_cast<uint8_t*>(GetProcAddress(sdl, "SDL_GetGamepadButton"));
    if (!fn) {
        log("SDL3.dll has no SDL_GetGamepadButton: the shift buttons can't be kept from the game");
        return HOOK_NO;
    }
    if (reinterpret_cast<uintptr_t>(fn) & 7) {
        log("SDL_GetGamepadButton isn't 8-byte aligned: not hooked");
        return HOOK_NO;
    }
    uint64_t head;
    memcpy(&head, fn, 8);
    if ((head & 0xFF) != 0xE9) return HOOK_WAIT;  // ViceHook hasn't hooked it yet
    int32_t rel;
    memcpy(&rel, fn + 1, 4);
    uint8_t* next = fn + 5 + rel;
    if (familyThere(next)) {
        g_family.store(true);
        g_behind = g_next.load() != nullptr;
        log("Vice Shift's plugin or Vice Throttle's is loaded too: this one leaves SDL_GetGamepadButton to it. Take "
            "that mod out (install.bat -RemoveMod) and start the game again");
        return HOOK_NO;
    }
    uint8_t* relay = relayNear(fn);
    if (!relay) {
        log("no memory near SDL3.dll for a jump: the shift buttons can't be kept from the game");
        return HOOK_NO;
    }
    uint8_t bytes[8];
    memcpy(bytes, &head, 8);
    const int32_t ours = static_cast<int32_t>(relay - (fn + 5));
    memcpy(bytes + 1, &ours, 4);
    uint64_t mine;
    memcpy(&mine, bytes, 8);
    g_next.store(reinterpret_cast<SdlButtonFn>(next), std::memory_order_release);  // before the jump goes live
    if (!swapHead(fn, mine, head)) return HOOK_WAIT;  // it changed under us: next time
    g_target = fn, g_sdl = sdl, g_oldHead = head, g_newHead = mine;
    g_hooked.store(true);
    log("the shift buttons are kept from the game while manual is on (SDL_GetGamepadButton, after ViceHook's hook)");
    return HOOK_DONE;
}

// Is our jump still the one at SDL_GetGamepadButton?
bool stillHooked() {
    if (GetModuleHandleW(L"SDL3.dll") != g_sdl) return false;  // SDL3.dll was loaded again: ViceHook hooks the new one
    uint64_t head;
    memcpy(&head, g_target, 8);
    return head == g_newHead;
}

void unhook() {
    if (!g_hooked.exchange(false)) {
        // (the other plugin's filter still leads to this one's relay: from now on that goes on past this module)
        if (g_behind) pointRelay(reinterpret_cast<uint64_t>(g_next.load()));
        return;
    }
    if (GetModuleHandleW(L"SDL3.dll") == g_sdl) swapHead(g_target, g_oldHead, g_newHead);  // only if it's still ours
    // The relay page stays, pointing at this module: a thread may be on its way through it. After an unload the
    // jump no longer leads there, as the swap above put ViceHook's own target back.
}

// ---- the game's own gearbox (build 1.0.2.1)
//
// The game updates each car's gearbox every physics step through one function. For the player's gearbox, while the
// mod holds a gear, the lowest and highest gears the update may pick are both set to that gear for the call and put
// back after it, so the game shifts there itself (its own shift, clutch and sound) and keeps it. Held in first, the
// reverse gear stays allowed, so braking to a stop still backs up as in the game. Only those two fields are written,
// only for the length of the call, and only ever narrowed: a limit the game itself set (a mission's or a script's
// cap on the gears) is never widened.
//
// The addresses belong to one game executable. Three checks, all passed before anything is hooked or called: ViceHook
// names this executable 1.0.2.1 (its timestamp, or its build name); the update starts with the bytes it has there;
// and the two functions that lead from a car to its gearbox are code that can be read.

constexpr uint32_t kBuildStamp = 1794606036u;    // the executable's PE timestamp: Xbox Series 1.0.2.1 (ViceHook's main.h)
constexpr uintptr_t kGearboxUpdate = 0x5199C60;  // RVAs in game build 1.0.2.1
constexpr uintptr_t kGuidToVehicle = 0x4372D0;
constexpr uintptr_t kVehicleToC10 = 0x5056860;
const uint8_t kGearboxHead[8] = {0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54};  // push r15/r14/r13/r12

// the gearbox's fields, 32-bit each
constexpr size_t kEngaged = 0xC4, kCount = 0xD4, kHighest = 0xD8, kLowest = 0xDC, kReverse = 0xE4, kFirst = 0xE8;
constexpr size_t kRatios = 0x28, kNoGears = 0xF5;

using GearboxUpdateFn = float (*)(void*, float, float, float, float, uint8_t, float, float, float, float, float,
                                  float, float, float);
using GuidToVehicleFn = void* (*)(const Ent*);
using VehicleToC10Fn = void* (*)(uint32_t);

// The game's update as it was. ViceHook writes it here itself, before its jump goes live: the detour can run on a
// physics thread the moment it does, so it is never copied over afterwards.
void* g_original;
std::atomic<uint8_t*> g_gearbox{nullptr};  // the player's car's gearbox, while it is driven with "native" on
std::atomic<float> g_engine{0.f}, g_redline{0.f};
std::atomic<int> g_engagedSeen{-1};
int g_hookId;           // script thread
const char* g_hookWhy;  // why the hook isn't in; tried once a load, the answer doesn't change

int32_t i32(const uint8_t* p, size_t at) {
    int32_t v;
    memcpy(&v, p + at, 4);
    return v;
}
void setI32(uint8_t* p, size_t at, int32_t v) { memcpy(p + at, &v, 4); }

float hkGearbox(void* gearbox, float throttle, float idle, float top, float engine, uint8_t a6, float a7, float a8,
                float a9, float a10, float a11, float a12, float a13, float a14) {
    const auto next = reinterpret_cast<GearboxUpdateFn>(__atomic_load_n(&g_original, __ATOMIC_ACQUIRE));
    if (!next) return 0.f;  // (never seen: the hook going in on another thread. One step skipped; the caller
                            // doesn't use the result)
    auto* p = static_cast<uint8_t*>(gearbox);
    // every other car's gearbox (traffic): passed on at once, not read
    if (!p || p != g_gearbox.load(std::memory_order_relaxed))
        return next(gearbox, throttle, idle, top, engine, a6, a7, a8, a9, a10, a11, a12, a13, a14);
    g_engine.store(engine, std::memory_order_relaxed), g_redline.store(top, std::memory_order_relaxed);
    const int hold = g_holdGear.load(std::memory_order_relaxed);
    const bool fresh = GetTickCount64() - g_stateAt.load(std::memory_order_relaxed) < 400;
    const int32_t count = i32(p, kCount), first = i32(p, kFirst), reverse = i32(p, kReverse);
    const int32_t highest = i32(p, kHighest), lowest = i32(p, kLowest);
    // the gear to hold, inside the game's own limits
    int32_t gear = first + hold - 1;
    if (gear > highest) gear = highest;
    if (gear < lowest) gear = lowest;
    const bool sane = count >= 2 && count <= 24 && first >= 0 && count - first > 1 && lowest >= 0 &&
                      highest < count && lowest <= highest && gear >= first;
    if (hold < 1 || !fresh || !sane) {
        const float r = next(gearbox, throttle, idle, top, engine, a6, a7, a8, a9, a10, a11, a12, a13, a14);
        g_engagedSeen.store(i32(p, kEngaged), std::memory_order_relaxed);
        return r;
    }
    int32_t low = gear;
    if (gear == first && reverse >= 0 && reverse < first) low = reverse > lowest ? reverse : lowest;
    setI32(p, kHighest, gear);
    setI32(p, kLowest, low);
    const float r = next(gearbox, throttle, idle, top, engine, a6, a7, a8, a9, a10, a11, a12, a13, a14);
    // put back, unless the update set a limit of its own meanwhile (then that one stays)
    if (i32(p, kHighest) == gear) setI32(p, kHighest, highest);
    if (i32(p, kLowest) == low) setI32(p, kLowest, lowest);
    g_engagedSeen.store(i32(p, kEngaged), std::memory_order_relaxed);
    return r;
}

// Is this the game executable the addresses belong to? SAID gets what ViceHook calls it, for the log.
bool knownBuild(char* said, size_t cap) {
    const uint32_t stamp = pGameVersion ? pGameVersion() : 0;
    char name[64] = "";
    if (pGameBuildName) pGameBuildName(name, static_cast<int>(sizeof(name)) - 1);
    name[sizeof(name) - 1] = 0;
    snprintf(said, cap, "%s, timestamp %u", name[0] ? name : "a build ViceHook has no name for",
             static_cast<unsigned>(stamp));
    return stamp == kBuildStamp || strstr(name, "1.0.2.1") != nullptr;
}

// The hook, once a load. NULL when it is in, else why not (plain words, no quotes: it goes into a JSON string).
const char* hookGearbox() {
    if (g_hookId) return nullptr;
    if (g_hookWhy) return g_hookWhy;
    if (!pHookInstall || !pGameBase || !pMemRead || !(pGameVersion || pGameBuildName)) {
        log("the game's own gearbox needs ViceHook 0.12.0 or newer");
        return g_hookWhy = "ViceHook is too old for the game's own gearbox";
    }
    char said[128];
    if (!knownBuild(said, sizeof(said))) {
        log("the game's own gearbox is known in game build 1.0.2.1 only; ViceHook says this one is %s", said);
        return g_hookWhy = "this game build isn't 1.0.2.1, the one the game's own gearbox is known in";
    }
    auto* base = static_cast<uint8_t*>(pGameBase());
    uint8_t head[8];
    if (!base || !pMemRead(base + kGearboxUpdate, head, sizeof(head))) {
        log("the game's own gearbox can't be used: the game's code can't be read where its gearbox update is");
        return g_hookWhy = "the game's gearbox update can't be read";
    }
    if (memcmp(head, kGearboxHead, sizeof(head)) != 0) {
        if (head[0] == 0xE9 || (head[0] == 0xFF && head[1] == 0x25)) {
            log("the game's own gearbox can't be used: another mod has hooked the game's gearbox update already (a "
                "manual gearbox mod?), and two can't work it at once");
            return g_hookWhy = "another mod already works the game's gearbox";
        }
        log("the game's own gearbox can't be used: its update doesn't start as it does in game build 1.0.2.1 (%s)",
            said);
        return g_hookWhy = "the game's gearbox update isn't where game build 1.0.2.1 has it";
    }
    const uintptr_t called[] = {kGuidToVehicle, kVehicleToC10};
    for (const uintptr_t rva : called) {
        uint8_t b = 0;
        if (!pMemRead(base + rva, &b, 1) || b == 0xCC || b == 0x00) {
            log("the game's own gearbox can't be used: no function at +0x%llX, where game build 1.0.2.1 has one",
                static_cast<unsigned long long>(rva));
            return g_hookWhy = "the way from a car to its gearbox isn't where game build 1.0.2.1 has it";
        }
    }
    const int id = pHookInstall(g_module, base + kGearboxUpdate, reinterpret_cast<void*>(&hkGearbox), &g_original,
                                kGearboxHead, sizeof(kGearboxHead));
    if (!id) {
        log("the game's own gearbox can't be used: ViceHook refused the hook on its update (ViceHook.log says why)");
        return g_hookWhy = "ViceHook refused the hook on the game's gearbox update";
    }
    if (!__atomic_load_n(&g_original, __ATOMIC_ACQUIRE)) {
        if (pHookRemove) pHookRemove(id);
        log("the game's own gearbox can't be used: ViceHook gave no way to call the game's own update");
        return g_hookWhy = "ViceHook gave no way to call the game's own gearbox update";
    }
    g_hookId = id;
    log("the game's own gearbox is hooked (its gearbox update, %s)", said);
    return nullptr;
}

// The player's car's gearbox: car -> CVehicle -> its handling component -> the gearbox in it. Only once the hook is
// in (its checks are what say this is the build these addresses belong to). Checked as a gearbox before use.
uint8_t* gearboxOf(Ent car, const char** why) {
    auto* base = static_cast<uint8_t*>(pGameBase());
    auto* vehicle = static_cast<uint8_t*>(reinterpret_cast<GuidToVehicleFn>(base + kGuidToVehicle)(&car));
    uint32_t ecs = 0;
    static Peek atVehicle, atGearbox;  // (the script thread)
    if (!vehicle || !peek(atVehicle, vehicle + 0x9C, &ecs, 4) || !ecs)
        return *why = "this car has no gearbox the mod can find", nullptr;
    auto* c10 = static_cast<uint8_t*>(reinterpret_cast<VehicleToC10Fn>(base + kVehicleToC10)(ecs));
    if (!c10) return *why = "this car has no gearbox the mod can find", nullptr;
    uint8_t* gb = c10 + 0x10;
    uint8_t f[0x100];
    if (!peek(atGearbox, gb, f, sizeof(f))) return *why = "this car's gearbox can't be read", nullptr;
    const int32_t count = i32(f, kCount), first = i32(f, kFirst), reverse = i32(f, kReverse);
    const int32_t engaged = i32(f, kEngaged), hi = i32(f, kHighest), lo = i32(f, kLowest);
    uint64_t ratios;
    memcpy(&ratios, f + kRatios, 8);
    if (f[kNoGears]) return *why = "this car has no gears (electric)", nullptr;
    if (count < 2 || count > 24 || first < 0 || first >= count || reverse < -1 || reverse >= count || engaged < 0 ||
        engaged >= count || lo < 0 || hi >= count || lo > hi || !ratios)
        return *why = "what was found for this car doesn't look like a gearbox", nullptr;
    if (count - first <= 1) return *why = "this car has one gear", nullptr;
    return gb;
}

void nativeTick(Ent car, bool driving, ULONGLONG now) {
    static ULONGLONG sentAt;
    static Ent seenCar;
    static const char* said;
    const bool want = g_native.load(std::memory_order_relaxed) &&
                      now - g_stateAt.load(std::memory_order_relaxed) < 1000;
    if (!want || !driving) {
        g_gearbox.store(nullptr, std::memory_order_release);  // (the gear to hold is the mod's to set: onState)
        seenCar = Ent{}, said = nullptr;
        return;
    }
    if (now - sentAt < 100 && car == seenCar) return;
    sentAt = now;
    const char* why = hookGearbox();
    uint8_t* gb = why ? nullptr : gearboxOf(car, &why);  // again each time: the game can swap it mid-drive
    if (gb != g_gearbox.load()) g_engagedSeen.store(-1), g_engine.store(0.f), g_redline.store(0.f);
    g_gearbox.store(gb, std::memory_order_release);
    if (car != seenCar) said = nullptr;
    seenCar = car;
    char json[192];
    if (!gb) {
        if (why != said) log("the game's own gearbox: %s", why), said = why;
        snprintf(json, sizeof(json), "{\"ok\":false,\"why\":\"%s\"}", why);
    } else {
        int32_t count = 0, first = 0;
        static Peek atCount, atFirst, atEngaged;
        peek(atCount, gb + kCount, &count, 4), peek(atFirst, gb + kFirst, &first, 4);
        int engaged = g_engagedSeen.load();
        if (engaged < 0) peek(atEngaged, gb + kEngaged, &engaged, 4);
        const float red = g_redline.load(), eng = g_engine.load();
        const double rpm = red > 1.f ? eng / red : 0.0;
        if (said) log("the game's own gearbox: found, %d forward gears", count - first), said = nullptr;
        snprintf(json, sizeof(json), "{\"ok\":true,\"count\":%d,\"gear\":%d,\"rpm\":%.3f}", count - first,
                 engaged - first + 1, rpm < 0 ? 0.0 : (rpm > 1.2 ? 1.2 : rpm));
    }
    if (pEmit) pEmit("viceunleashed:gearbox", json);
}

// ---- the in-car view (build 1.0.2.1)
//
// The game works its first-person camera out afresh each frame, and the last thing it does with it is one call. That
// call goes through a small thunk of ours first: it hands the finished camera to onFirstPerson, which adds the lean and
// the look neckfx.h works out, and then goes on to the game's own function as if nothing had been in between. The game
// rebuilds the camera on the next frame, so nothing adds up, and with nothing to add nothing is written.
//
// Only the 4 bytes that say where the call goes are changed, in one 8-byte write; the thunk is a CALL's target, not a
// jump's, so the stack is as the game's function expects it. When another mod has that call already, it is left alone.
//
// First person itself is asked for as ViceHook's cameraViewModeSet does (newer than the 0.24.0 this plugin runs on):
// the view's component takes a request each frame, and is given third person and then its own "no request" back.

constexpr uintptr_t kFinalizeCall = 0x0420C5A1, kFinalize = 0x00FBCF70;  // the call, and the function it goes to
constexpr uintptr_t kViewState = 0x05047900, kViewStateVtable = 0x065B7D70;
constexpr uintptr_t kFirstPersonVtable = 0x065B5F10, kLookVtable = 0x065B8C00;
constexpr uintptr_t kGameMs = 0x0ABBEF40, kGameStep = 0x0ABBEF4C;  // the game's timer, and this frame's length on it (s)
const uint8_t kFinalizeCallBytes[5] = {0xE8, 0xCA, 0x09, 0xDB, 0xFC};

constexpr size_t kViewMode = 0x98, kViewRequest = 0xA8;              // int32: 0 third person, 2 first person, -1 none
constexpr size_t kLookHelper = 0x1080, kLookedAt = 0x1B80;           // in the camera: when the player last looked round
constexpr int32_t kThird = 0, kFirstPerson = 2, kNoRequest = -1;
constexpr uint32_t kLookRestMs = 1500;  // after the player's own look the head stays the game's this long
// The hood and bumper views, from the driver's eyes: metres ahead of them and below them (mountShift)
constexpr float kHoodAhead = 0.85f, kHoodDown = 0.05f, kBumperAhead = 2.6f, kBumperDown = 0.65f;
constexpr float kBowDown = 0.3f;  // a boat's bow view: below the driver's eyes (how far ahead, the mod says)

#define VS_MS_ABI __attribute__((ms_abi))  // (the game's calling convention; the tests run this on Linux)

struct Packed {  // a place as the game keeps it: metres inside a 32 m square, and which square
    float x, y, z;
    int16_t sx, sy;
};
struct Axis {
    float x, y, z, pad;
    neckfx::Vec vec() const { return {x, y, z}; }
    void set(neckfx::Vec v) { x = v.x, y = v.y, z = v.z; }
};
struct Pose {  // the same in a camera (+0x20) and in a car (+0x40)
    Axis right, forward, up;
    Packed at;
};
static_assert(sizeof(Pose) == 0x40, "three axes and a packed place");

std::atomic<bool> g_neckWant{false}, g_neckLook{false};  // what the mod asked for
std::atomic<float> g_neckSlide{0.5f}, g_neckTrack{0.7f}, g_neckSteer{0.f}, g_neckFar{20.f};  // NeckFX's options
std::atomic<float> g_optLean{1.f}, g_optTilt{1.f}, g_optPush{1.f}, g_optBumps{1.f};  // ours: shares of NeckFX's own
std::atomic<float> g_optUp{0.f}, g_optFwd{0.f};                                      // the head from the seat's place, m
std::atomic<float> g_optSlidePace{1.f}, g_optSteerPace{1.f}, g_optRoadPace{1.f};     // how fast each look follows
std::atomic<float> g_optSlideFrom{1.f};                                              // NeckFX's dead zone, the share kept
std::atomic<float> g_optSmooth{1.f}, g_optInertia{0.f};                              // neckfx::Settings: smooth, inertia
std::atomic<float> g_optVelocity{-1.f}, g_optHorizon{0.f};  // neckfx::Settings: velocity; the share of the car's roll taken off
// The head by inertia's own numbers, when the mod says any (neck_tune in config.lua, for dialling it in while the game
// runs): neckfx::Tune's, in its order. Not a number: the built-in one.
constexpr struct { const char* name; float neckfx::Tune::* at; float low, high; } kTune[] = {
    {"qswing", &neckfx::Tune::swing, 0.f, 0.4f},   {"qhold", &neckfx::Tune::hold, 0.f, 1.f},
    {"qrest", &neckfx::Tune::rest, 0.1f, 5.f},     {"qlean", &neckfx::Tune::lean, 0.f, 0.06f},
    {"qtilt", &neckfx::Tune::tilt, 0.f, 0.1f},     {"qbrake", &neckfx::Tune::brake, 0.f, 0.08f},
    {"qpower", &neckfx::Tune::power, 0.f, 0.05f},  {"qnod", &neckfx::Tune::nod, 0.f, 0.08f},
    {"qbob", &neckfx::Tune::bob, 0.f, 0.05f},      {"qneck", &neckfx::Tune::neck, 0.01f, 0.5f},
    {"qspring", &neckfx::Tune::spring, 0.01f, 0.5f},
    {"qslow", &neckfx::Tune::slow, 0.f, 30.f},     {"qfull", &neckfx::Tune::full, 0.f, 60.f},
    {"qlook", &neckfx::Tune::look, 0.5f, 50.f}};
constexpr size_t kTunes = sizeof(kTune) / sizeof(kTune[0]);
std::atomic<float> g_tune[kTunes];
std::atomic<bool> g_tuneSaid{false};
// The rider's view on a bike (riderfx.h): its numbers as the mod says them (bike_neck_tune in config.lua), riderfx::Tune's.
// "rider" is the share of all of it and is 0 unless the mod says otherwise, which it does on a bike; not a number
// for one of the others: the built-in one.
constexpr struct { const char* name; float riderfx::Tune::* at; float low, high; } kRide[] = {
    {"rider", &riderfx::Tune::on, 0.f, 1.f},        {"rlevel", &riderfx::Tune::level, 0.f, 1.f},
    {"rpitch", &riderfx::Tune::pitch, 0.f, 1.f},    {"rcalm", &riderfx::Tune::calm, 0.f, 2.f},
    {"rsoft", &riderfx::Tune::soft, 0.f, 2.f},      {"rfirm", &riderfx::Tune::firm, 0.005f, 0.5f},
    {"rstill", &riderfx::Tune::still, 0.f, 2.f},    {"rhang", &riderfx::Tune::hang, 0.f, 1.f},
    {"rreach", &riderfx::Tune::reach, 0.f, 1.f},    {"rdrift", &riderfx::Tune::drift, 0.f, 1.f}};
constexpr size_t kRides = sizeof(kRide) / sizeof(kRide[0]);
std::atomic<float> g_ride[kRides];
std::atomic<int> g_optView{0};                                                       // 0 the seat, 1 the hood, 2 the bumper, 3 a boat's bow
std::atomic<float> g_optBow{2.f}, g_optBowUp{0.f};                                   // the bow: metres ahead of the boat's middle
std::atomic<float> g_neckUp{0.f}, g_neckFwd{0.f};                                              // the head from the seat, m
std::atomic<ULONGLONG> g_neckAt{0};                      // and when
std::atomic<uint8_t*> g_neckCar{nullptr};                // the player's CVehicle while the view is wanted
// When the script thread last handed a car to a camera's thread (GetTickCount64): the game was running then and the
// car was there. A camera reads the car as it is only while that is no older than kVouchMs; with the script thread
// held up (a loading screen, the pause menu) it asks first, as before.
constexpr ULONGLONG kVouchMs = 150;
std::atomic<ULONGLONG> g_carVouchedAt{0};
inline bool carVouched() { return GetTickCount64() - g_carVouchedAt.load(std::memory_order_relaxed) < kVouchMs; }
// R3 looks behind: the drift camera itself, which keeps it from the game (KEPT), or the game, which cuts there. Each press
// and each letting go is handed on as the game reads it (viceGlideR3), on the pad it is pressed on.
std::atomic<void*> g_r3Pad{nullptr};
std::atomic<ULONGLONG> g_r3At{0};  // when it was last read as down there
std::atomic<bool> g_r3Kept{false};
void r3Seen(void* pad, bool down, bool kept) {
    void* const was = g_r3Pad.load(std::memory_order_relaxed);
    if (!down && (!was || was != pad)) return;  // (nearly every read there is)
    const ULONGLONG now = GetTickCount64();
    if (down) {
        // (another pad's, while the first is still read as down: a pad that was taken away with R3 down isn't)
        const bool held = was && (was == pad || now - g_r3At.load(std::memory_order_relaxed) < 500);
        if (!was || was == pad || !held) g_r3At.store(now, std::memory_order_relaxed);
        if (held) return;
        g_r3Kept.store(kept, std::memory_order_relaxed);
    }
    g_r3Pad.store(down ? pad : nullptr, std::memory_order_relaxed);
    viceGlideR3(down, g_r3Kept.load(std::memory_order_relaxed), g_neckCar.load(std::memory_order_relaxed) != nullptr);
}
std::atomic<uint32_t> g_neckFrames{0};                   // for the log: frames worked on, the furthest look and lean
std::atomic<float> g_neckTurn{0.f}, g_neckLean{0.f};
bool g_neckIn;                                           // the call goes through our thunk (script thread)
const char* g_neckWhy;                                   // why it doesn't; tried once a load
uint8_t* g_neckCell;                                     // the 8 bytes the call is in
uint64_t g_neckOld, g_neckNew;                           // as the game has them, and with our call

bool sound(const Pose& p) {
    for (const Axis* a : {&p.right, &p.forward, &p.up}) {
        const float n = neckfx::dot(a->vec(), a->vec());
        if (!(n > 0.8f && n < 1.2f)) return false;  // (not a number fails too)
    }
    return std::fabs(neckfx::dot(p.right.vec(), p.forward.vec())) < 0.05f && std::isfinite(p.at.x) &&
           std::isfinite(p.at.y) && std::isfinite(p.at.z);
}

// Moves a place by D metres. The square changes only when the place leaves it.
Packed moved(Packed p, neckfx::Vec d) {
    const auto along = [](float& v, int16_t& square, float by) {
        const bool inside = v >= 0;
        v += by;
        if (v >= 32) v -= 32, square++;
        else if (v < (inside ? 0 : -32)) v += 32, square--;
    };
    along(p.x, p.sx, d.x), along(p.y, p.sy, d.y);
    p.z += d.z;
    return p;
}

// What the head does, from the car's place on each frame. Only the thread the game works its camera out on uses it.
class Head {
public:
    // The lean for this frame, at the game's time MS with a frame STEP seconds long. LOOK: the head may turn. REACH: how
    // many metres ahead the road look goes.
    neckfx::Lean at(const Pose& car, uint32_t ms, float step, bool look, const neckfx::Settings& s, float reach) {
        if (known_ && ms == ms_) return kind_ = kAgain, lean_;  // the same frame again, or the game is paused: as it is
        const uint32_t gap = ms - ms_;
        if (!known_ || gap > 350) {  // the first frame, or the first after a break
            *this = Head();
            known_ = true, ms_ = ms, was_ = car.at, mix_ = look ? 1.f : 0.f, kind_ = kBegan;
            ride_.start(car.right.vec());
            return lean_;
        }
        // the time since the last frame: the game's own step, or its timer when a frame was missed in between
        float dt = std::isfinite(step) && step >= 0.0005f && step <= 0.25f ? step : float(gap) * 0.001f;
        if (float(gap) > dt * 1500.f + 1.5f) dt = float(gap) * 0.001f;
        ms_ = ms;

        const neckfx::Vec moved{car.at.x - was_.x + 32.f * float(car.at.sx - was_.sx),
                                car.at.y - was_.y + 32.f * float(car.at.sy - was_.sy), car.at.z - was_.z};
        was_ = car.at, kind_ = kNew, dt_ = dt, moved_ = moved;
        car_ = ride_.car(moved, car.right.vec(), car.forward.vec(), car.up.vec(), dt, reach, s.smooth);
        mix_ = std::clamp(mix_ + (look ? dt / 0.7f : -dt / 0.15f), 0.f, 1.f);
        car_.lookMix = mix_ * mix_ * (3 - 2 * mix_);
        fresh_ = true;
        return lean_ = neck_.step(car_, s);
    }
    void reset() { *this = Head(); }
    // For the log: the car as the head had it on the frame just worked out, once (NULL: the frame was no new one)
    const neckfx::Car* fresh() {
        const bool was = fresh_;
        fresh_ = false;
        return was ? &car_ : nullptr;
    }
    const neckfx::Neck& neck() const { return neck_; }
    // What the last call of at() was: the frame before once more, the first frame (or the first after a break), or a
    // new frame, DT seconds after the one before with the car MOVED so far since (metres, in the world).
    enum Kind { kAgain, kBegan, kNew };
    Kind kind() const { return kind_; }
    float dt() const { return dt_; }
    neckfx::Vec moved() const { return moved_; }

private:
    Kind kind_ = kAgain;
    float dt_ = 0;
    neckfx::Vec moved_;
    neckfx::Ride ride_;  // (the car's speeds and pushes from its places, the road ahead: neckfx.h)
    neckfx::Neck neck_;
    neckfx::Lean lean_;
    neckfx::Car car_;
    Packed was_{};
    uint32_t ms_ = 0;
    float mix_ = 0;
    bool known_ = false, fresh_ = false;
};
Head g_head;
std::atomic_flag g_headBusy = ATOMIC_FLAG_INIT;

void raise(std::atomic<float>& most, float v) {
    if (v > most.load(std::memory_order_relaxed)) most.store(v, std::memory_order_relaxed);
}

// The view straight ahead when the in-car view starts (his word, Dec 23: "once you start in car, start it centered").
// The game's first person comes up looking wherever its camera looked before, sideways out of a slide. From the
// first frame the view is turned round the car's up axis onto the nose, by as much as the game's view is off it,
// until the game's own view has come round to the nose (within 2 degrees) or the player looks round himself; then
// what is left of it is let go over 0.3 s. Nothing is written while there is nothing to turn.
struct Centre {
    bool armed = true, on = false;
    float share = 0;
} g_centre;
neckfx::Vec turnedRound(neckfx::Vec v, neckfx::Vec axis, float angle) {  // (Rodrigues; AXIS a unit vector)
    const float c = std::cos(angle), s = std::sin(angle);
    return v * c + neckfx::cross(axis, v) * s + axis * (neckfx::dot(axis, v) * (1 - c));
}
// Turns POSE's axes; true when it changed them.
bool centreView(Pose& pose, const Pose& car, bool looking, float step) {
    Centre& k = g_centre;
    const neckfx::Vec f = pose.forward.vec();
    const float off = std::atan2(neckfx::dot(f, car.right.vec()), neckfx::dot(f, car.forward.vec()));
    if (k.armed) k.armed = false, k.on = true, k.share = 1;
    if (k.on && (looking || std::fabs(off) < 0.035f)) k.on = false;
    if (!k.on) k.share = std::max(0.f, k.share - std::clamp(step, 0.f, 0.1f) / 0.3f);
    const float angle = off * k.share;  // (about the car's up axis, from its right towards its nose)
    if (!(std::fabs(angle) > 1e-5f)) return false;
    const neckfx::Vec up = car.up.vec();
    pose.forward.set(neckfx::unit(turnedRound(f, up, angle)));
    pose.right.set(neckfx::unit(turnedRound(pose.right.vec(), up, angle)));
    pose.up.set(neckfx::unit(turnedRound(pose.up.vec(), up, angle)));
    return true;
}

// ---- a weapon out in the other views (his word, Jan 1, 2:53 AM, of the drift camera's: "make this change to all the
// other cameras for every other vehicle so the gun is available to use, because it's perfect")
// The same look and aim (orbitfx.h) in the views from inside, and behind an aircraft. The mod says it ("viceunleashed:aim")
// on every one of its frames while a weapon is out, and once as it is away; without that word nothing here is run.
struct AimWord {
    orbitfx::Mode mode = orbitfx::OFF;
    float sx = 0, sy = 0;      // the right stick: right, up
    float top = 0, high = -1;  // metres: the vehicle's top over its middle (0: not known); its height over the ground (under 0: not known)
    bool air = false;          // in an aircraft, behind it
    orbitfx::Tune orb;
    uint32_t ms = 0;           // the game's time when it came
};
AimWord g_aimWord;
std::atomic_flag g_aimLock = ATOMIC_FLAG_INIT;
std::atomic<ULONGLONG> g_aimAt{0};        // when it came last with a weapon out
std::atomic<uint8_t*> g_airCar{nullptr};  // the aircraft's CVehicle, while that is wanted
constexpr uint32_t kAimStaleMs = 400, kAimStickMs = 150;  // of the game's time
AimWord aimWord() {
    while (g_aimLock.test_and_set(std::memory_order_acquire)) {}
    const AimWord w = g_aimWord;
    g_aimLock.clear(std::memory_order_release);
    return w;
}
// For the log (aimTick): the camera placed last with a weapon out, where it looks, and when that was
std::atomic<uint8_t*> g_outCam{nullptr};
std::atomic<float> g_outYaw{0.f}, g_outUp{0.f};
std::atomic<ULONGLONG> g_outAt{0};
void sayOut(uint8_t* cam, neckfx::Vec f) {
    g_outYaw.store(std::atan2(f.y, f.x), std::memory_order_relaxed);
    g_outUp.store(std::asin(std::clamp(f.z, -1.f, 1.f)), std::memory_order_relaxed);
    g_outCam.store(cam, std::memory_order_relaxed), g_outAt.store(GetTickCount64(), std::memory_order_relaxed);
}
inline float smooth01(float x) { return x = std::clamp(x, 0.f, 1.f), x * x * (3 - 2 * x); }

// In the views from inside. The camera stays where the view has it and turns there. Until he touches the stick, or
// fires, the view is the one without a weapon, held on the nose: what the game's own view does under the same stick is
// turned out of it (NOSE), or it would turn twice. A camera on the hood, at the bumper or on a bow has the whole vehicle
// behind it: as he turns round it goes up and back to over the roof, so that his shot doesn't meet his own car.
struct InAim {
    orbitfx::Orbit orbit;
    bool in = false;  // a weapon is out, or the view is on its way back from it
    float nose = 0, gun = 0, speed = 0;
} g_inAim;
constexpr float kInLow = -35, kInHigh = 35;  // degrees the view may look up, from the vehicle's own level
constexpr float kRoundFrom = 0.8f, kRoundOver = 1.7f;  // radians off the nose: the way to over the roof, from and for
constexpr float kHoodUp = 0.2f, kRoofUp = 0.35f;  // metres: the hood's view higher with a weapon out; over the roof

// A view fixed to the car (the hood, the bumper, a boat's bow) looks where the nose points, always (his word, Dec 31:
// "the hood cam and the front bumper one shouldn't have any of the swings. It should just be a fixed cam so that when
// you turn, it doesn't swing left or right"). The head no longer turns there (neckfx.h); and whatever the game's own
// first-person view does against the car on its own, coming round late after a turn or looking where it looked before,
// is turned back onto the nose, about the car's up axis. The player's own look round is his: while he looks, and for
// kLookRestMs after, the view is let go over a quarter of a second, and taken back over half a second. A view far off
// the nose (looking behind) is let go at once: the game cuts there, and so does this.
struct Fixed {
    float share = 1;
} g_fixed;
constexpr float kFixedMost = 0.6f;  // radians off the nose: further is a look of the game's or the player's
// PART: the share of it that is turned back (the driver's seat: see leanCamera).
bool fixView(Pose& pose, const Pose& car, bool looking, float step, bool whole = false, float part = 1) {  // (WHOLE: however far off)
    Fixed& k = g_fixed;
    const neckfx::Vec f = pose.forward.vec();
    const float off = std::atan2(neckfx::dot(f, car.right.vec()), neckfx::dot(f, car.forward.vec()));
    const float d = std::isfinite(step) ? std::clamp(step, 0.f, 0.1f) : 0.f;
    if (std::fabs(off) > kFixedMost && !whole) k.share = 0;
    else k.share = std::clamp(k.share + (looking ? -d / 0.25f : d / 0.5f), 0.f, 1.f);
    const float angle = off * k.share * k.share * (3 - 2 * k.share) * part;
    if (!(std::fabs(angle) > 1e-5f)) return false;
    const neckfx::Vec up = car.up.vec();
    pose.forward.set(neckfx::unit(turnedRound(f, up, angle)));
    pose.right.set(neckfx::unit(turnedRound(pose.right.vec(), up, angle)));
    pose.up.set(neckfx::unit(turnedRound(pose.up.vec(), up, angle)));
    return true;
}

// What the in-car view did, for the log (it can't be seen from here, so the log has to say how it went): gathered on
// the camera's thread, a frame at a time, and put every 32 frames where the script's thread reads it when the view
// is given back.
enum {
    kInMs, kInLongest, kInLook, kInSwing, kInLean, kInTilt, kInForward, kInBack, kInDown, kInUp, kInBob, kInOff,
    kInAcross, kInAlong, kInFromBelow, kInCar, kInView, kInInertia, kInSmooth, kInWhich, kInCount
};
std::atomic<float> g_inCar[kInCount];
std::atomic<bool> g_inCarAgain{false};  // the script's thread read it: start afresh
struct InCar {
    uint32_t frames = 0;
    double seconds = 0, heading = 0;
    float most[kInCount] = {};
    float was[3] = {}, changed[3] = {};
    float inertia = 0, smooth = 0, which = 0;  // as they were on the last frame: by the time the log is written the mod has said "in 0"
    neckfx::Uneven car, view;
    void add(const neckfx::Lean& l, const neckfx::Car& c, const neckfx::Neck& neck, const neckfx::Settings& s, float off,
             bool looking, int viewNow) {
        const auto raise = [this](int at, float v) { most[at] = std::max(most[at], v); };
        const float deg = 57.29578f;
        inertia = s.inertia, smooth = s.smooth, which = float(viewNow);
        if (frames++) {
            const float g[3] = {c.gSide, c.gForward, c.gUp};
            for (int i = 0; i < 3; i++) changed[i] += std::fabs(g[i] - was[i]);
        }
        was[0] = c.gSide, was[1] = c.gForward, was[2] = c.gUp;
        seconds += c.dt;
        raise(kInLongest, c.dt * 1000.f);
        raise(kInLook, std::fabs(std::atan(neck.look())) * deg), raise(kInSwing, std::fabs(std::atan(neck.swing())) * deg);
        raise(kInLean, std::fabs(l.moveSide) * 1000.f), raise(kInTilt, std::fabs(std::atan(l.tiltSide)) * deg);
        raise(kInForward, (l.moveForward - s.seatForward) * 1000.f), raise(kInBack, (s.seatForward - l.moveForward) * 1000.f);
        raise(kInDown, -std::atan(l.lookUp) * deg), raise(kInUp, std::atan(l.lookUp) * deg);
        raise(kInBob, std::fabs(l.moveUp - s.seatUp) * 1000.f);
        if (!looking) raise(kInOff, std::fabs(off) * deg);
        // how evenly the world goes past: the car's own heading, and the view's (the car's and the head's look)
        if (c.teleported) car.rest(), view.rest();
        heading += double(c.turn) * c.dt * deg;
        car.add(heading, c.dt), view.add(heading + std::atan(l.lookSide) * deg, c.dt);
        if (frames % 32 == 0) say();
    }
    void say() const {
        const float n = float(frames > 1 ? frames - 1 : 1);
        for (int i = kInLongest; i <= kInOff; i++) g_inCar[i].store(most[i], std::memory_order_relaxed);
        g_inCar[kInMs].store(float(seconds * 1000.0 / std::max(frames, 1u)), std::memory_order_relaxed);
        for (int i = 0; i < 3; i++) g_inCar[kInAcross + i].store(changed[i] / n, std::memory_order_relaxed);
        g_inCar[kInCar].store(car.rough(), std::memory_order_relaxed);
        g_inCar[kInView].store(view.rough(), std::memory_order_relaxed);
        g_inCar[kInInertia].store(inertia, std::memory_order_relaxed), g_inCar[kInSmooth].store(smooth, std::memory_order_relaxed);
        g_inCar[kInWhich].store(which, std::memory_order_relaxed);
    }
} g_inCarNow;  // (the camera's thread)

// The rider's view on a bike (riderfx.h): the one camera's thread works it out, and what it did goes where the script's
// thread reads it for the log, every 32 frames, as the in-car view's does.
riderfx::Rider g_rider;
enum {
    kRodeFrames, kRodeSeconds, kRodeLevel, kRodeGameShare, kRodeGameOff, kRodeLow, kRodeHigh = kRodeLow + 3,
    kRodeBehind = kRodeHigh + 3, kRodeSlip, kRodeMoved, kRodeLean, kRodeNose, kRodeLeanPace, kRodeRollPace, kRodeNoseRough,
    kRodeHeadingRough, kRodeBikeRough, kRodeHorizonRough, kRodeCount
};
std::atomic<float> g_rode[kRodeCount];
std::atomic<bool> g_rodeAgain{false};  // the script's thread read it: start afresh
void sayRode(float level) {
    const riderfx::Seen& n = g_rider.seen();
    const auto put = [](int at, float v) { g_rode[at].store(v, std::memory_order_relaxed); };
    put(kRodeFrames, float(n.frames)), put(kRodeSeconds, float(n.seconds)), put(kRodeLevel, level);
    put(kRodeGameShare, n.share()), put(kRodeGameOff, n.gameOff);
    for (int i = 0; i < 3; i++) put(kRodeLow + i, n.low[i]), put(kRodeHigh + i, n.high[i]);
    put(kRodeBehind, n.behind), put(kRodeSlip, n.slip), put(kRodeMoved, n.moved), put(kRodeLean, n.leanMost), put(kRodeNose, n.noseMost);
    put(kRodeLeanPace, n.leanPace), put(kRodeRollPace, n.rollPace);
    put(kRodeNoseRough, n.nose.rough()), put(kRodeHeadingRough, n.heading.rough());
    put(kRodeBikeRough, n.bike.rough()), put(kRodeHorizonRough, n.horizon.rough());
}

// The hood and bumper views (his word, Dec 23: "one front hood mounted, like Gran Turismo maybe, and then another like
// in front of the bumper"). The game's first-person camera is kept, with its own looking round, and moved from the
// driver's eyes to a place on the car's middle line: over the hood just ahead of the windscreen, or ahead of the
// bumper, low. The game gives a plugin no car sizes, so the place is measured from the driver's eyes, which sit
// much the same way behind the windscreen in every car; the menu's height and forward move it.
// How far to move the camera, in the world's axes. VIEW: 1 the hood, 2 the bumper, 3 the bow of a boat:
// BOW metres ahead of its middle (the mod knows its length) and BOWUP over the usual height, with the whole boat between
// the driver and there.
neckfx::Vec mountShift(const Pose& cam, const Pose& car, int view, float bow = 0, float bowUp = 0) {
    const neckfx::Vec right = car.right.vec(), forward = car.forward.vec(), up = car.up.vec();
    const neckfx::Vec eyes{cam.at.x - car.at.x + 32.f * float(cam.at.sx - car.at.sx),
                           cam.at.y - car.at.y + 32.f * float(cam.at.sy - car.at.sy), cam.at.z - car.at.z};
    const float reach = view == 3 ? 30.f : 5.f;
    if (!(neckfx::dot(eyes, eyes) < reach * reach)) return {};  // (not a seat in this car: left where it is)
    if (view == 3) return right * -neckfx::dot(eyes, right) + forward * (bow - neckfx::dot(eyes, forward)) + up * (bowUp - kBowDown);
    const float ahead = view == 2 ? kBumperAhead : kHoodAhead, down = view == 2 ? kBumperDown : kHoodDown;
    return right * -neckfx::dot(eyes, right) + forward * ahead + up * -down;
}

// POSE: the view as it is without a weapon; turned to where he looks and, a mounted one, moved for it.
void aimInside(Pose& pose, const Pose& car, const AimWord& w, bool gun, int view, uint32_t ms, float dt, neckfx::Vec went) {
    InAim& a = g_inAim;
    const bool begins = !a.in;
    if (begins) a.orbit.reset(), a.gun = 0, a.in = true;
    if (dt > 0) a.speed = std::min(std::sqrt(neckfx::dot(went, went)) / dt, 100.f);
    a.gun = std::clamp(a.gun + (gun ? dt : -dt) / 0.6f, 0.f, 1.f);
    const neckfx::Vec f = pose.forward.vec(), n = car.up.vec();
    if (f.x * f.x + f.y * f.y < 1e-3f) return;
    const float heading = std::atan2(car.forward.y, car.forward.x);
    orbitfx::In in;
    in.yaw = std::atan2(f.y, f.x), in.pitch = std::asin(std::clamp(f.z, -1.f, 1.f));
    in.mode = gun ? w.mode : orbitfx::LOOK, in.over = !gun, in.speed = a.speed;
    if (gun && ms - w.ms <= kAimStickMs) in.sx = w.sx, in.sy = w.sy;
    // (he was looking aside as he took it out: the view stays there, as if he had turned it with the stick)
    if (begins && gun && std::fabs(chasefx::wrap(in.yaw - heading)) > 0.15f) in.mode = orbitfx::AIM;
    const float yawNow = a.orbit.active() ? a.orbit.yaw() : in.yaw;
    const float hill = n.z > 0.3f ? std::atan(std::clamp(-(n.x * std::cos(yawNow) + n.y * std::sin(yawNow)) / n.z, -1.f, 1.f)) : 0.f;
    in.low = kInLow * orbitfx::kDeg + hill, in.high = kInHigh * orbitfx::kDeg + hill;
    a.orbit.step(in, dt > 0 ? dt : begins ? 1e-3f : 0.f, w.orb);
    if (!gun && !a.orbit.active() && !(a.gun > 0)) return void(a.in = false);
    float round = 0;
    if (a.orbit.active()) {
        const float yaw = a.orbit.yaw(), up = a.orbit.pitch(), m = a.orbit.mix();
        // the horizon comes level with it, as far as the view is his
        const auto level = [](float y) { return neckfx::Vec{std::sin(y), -std::cos(y), 0}; };
        const neckfx::Vec r0 = level(in.yaw), u0 = neckfx::cross(r0, f), side = pose.right.vec();
        const float roll = std::atan2(neckfx::dot(side, u0), neckfx::dot(side, r0)) * (1 - m);
        const neckfx::Vec to{std::cos(yaw) * std::cos(up), std::sin(yaw) * std::cos(up), std::sin(up)};
        const neckfx::Vec r1 = level(yaw), u1 = neckfx::cross(r1, to);
        pose.forward.set(to);
        pose.right.set(neckfx::unit(r1 * std::cos(roll) + u1 * std::sin(roll)));
        pose.up.set(neckfx::unit(u1 * std::cos(roll) + r1 * -std::sin(roll)));
        round = smooth01((std::fabs(chasefx::wrap(yaw - heading)) - kRoundFrom) / kRoundOver);
    }
    if (view == 0) return;
    const neckfx::Vec at{pose.at.x - car.at.x + 32.f * float(pose.at.sx - car.at.sx),
                         pose.at.y - car.at.y + 32.f * float(pose.at.sy - car.at.sy), pose.at.z - car.at.z};
    const float ahead = neckfx::dot(at, car.forward.vec()), was = neckfx::dot(at, n);
    const float up = was + (view == 1 ? kHoodUp * smooth01(a.gun) : 0.f), turn = round * 1.5707963f;  // (up first, then back)
    const float roof = std::max(up, (w.top > 0 ? w.top : 0.9f) + kRoofUp);
    const neckfx::Vec by = n * (up + (roof - up) * std::sin(turn) - was) + car.forward.vec() * (-ahead * (1 - std::cos(turn)));
    if (neckfx::dot(by, by) < 900.f) pose.at = moved(pose.at, by);
}

void leanCamera(uint8_t* cam) {
    auto* base = static_cast<uint8_t*>(pGameBase());
    uint8_t* car = g_neckCar.load(std::memory_order_acquire);
    if (!car) return g_centre = Centre(), g_fixed = Fixed(), g_inAim = InAim(), g_rider.reset(), g_head.reset();
    struct { uint64_t vtable; uint8_t between[0x18]; Pose pose; } c;
    Pose p;
    static Peek atCamera, atCar, atHelper, atLooked;  // (the camera's thread)
    if (!carVouched()) atCar = Peek{};
    if (!peek(atCamera, cam, &c, sizeof(c)) || c.vtable != reinterpret_cast<uint64_t>(base + kFirstPersonVtable)) return;
    if (!peek(atCar, car + 0x40, &p, sizeof(p)) || !sound(p) || !sound(c.pose)) return g_rider.reset(), g_head.reset();
    uint32_t ms;
    float step;
    memcpy(&ms, base + kGameMs, 4), memcpy(&step, base + kGameStep, 4);
    // the player's own look round (the right stick, the mouse) goes before the head's
    bool look = g_neckLook.load(std::memory_order_relaxed);
    uint64_t helper = 0;
    struct { uint32_t at; uint8_t now; } looked{};
    const bool known = peek(atHelper, cam + kLookHelper, &helper, 8) &&
                       helper == reinterpret_cast<uint64_t>(base + kLookVtable) &&
                       peek(atLooked, cam + kLookedAt, &looked, 5);
    if (look && known) look = !looked.now && !(looked.at && ms - looked.at < kLookRestMs);
    const int view = g_optView.load(std::memory_order_relaxed);
    const neckfx::Vec gameLooks = c.pose.forward.vec();
    const float off = std::atan2(neckfx::dot(gameLooks, p.right.vec()), neckfx::dot(gameLooks, p.forward.vec()));
    // (a weapon out: aimInside, further down)
    InAim& a = g_inAim;
    const AimWord w = aimWord();
    const bool gun = !w.air && w.mode >= orbitfx::GUN && ms - w.ms <= kAimStaleMs, aims = gun || a.in;
    bool nosed = false;
    if (aims || a.nose > 0) {
        // (the game's view is taken onto the nose over 0.4 s, and given back once it is there itself or he looks round)
        const bool own = looked.now || std::fabs(off) < (view != 0 ? 0.5f : 0.05f);
        const float by = aims ? 1.f : own || a.nose < 1 ? -1.f : 0.f;
        a.nose = std::clamp(a.nose + by * std::clamp(step, 0.f, 0.1f) / 0.4f, 0.f, 1.f);
        const neckfx::Vec up = p.up.vec();
        for (Axis* x : {&c.pose.forward, &c.pose.right, &c.pose.up})
            x->set(neckfx::unit(turnedRound(x->vec(), up, off * smooth01(a.nose))));
        nosed = true;
    }
    // The seat's view on a bike is the rider's (riderfx.h), when the mod says so: built from the bike, further down
    riderfx::Tune ride;
    ride.on = 0;
    if (view == 0)
        for (size_t i = 0; i < kRides; i++) {
            const float v = g_ride[i].load(std::memory_order_relaxed);
            if (std::isfinite(v)) ride.*kRide[i].at = std::clamp(v, kRide[i].low, kRide[i].high);
        }
    const bool riding = ride.on > 0.001f;
    // (a view fixed to the car is held on the nose throughout; the seat's is put there once, as it starts)
    bool centred = false;
    if (view != 0) centred = fixView(c.pose, p, !look && !aims, step, nosed), g_centre.armed = false;
    else if (riding) g_centre.armed = false, g_fixed = Fixed();
    else centred = centreView(c.pose, p, !g_neckLook.load(std::memory_order_relaxed) || aims || (known && looked.now), step);
    // The game's own first-person view comes round after the car too, by up to 13 degrees in his drives of Jan 2. The
    // head's turning is all neckfx.h's, as it is in Assetto Corsa, so that is turned back onto the nose as it is for the
    // hood; a mod from before his look into a slide (no "velocity") has it so in a slow car only.
    const bool his = g_optVelocity.load(std::memory_order_relaxed) >= 0;
    if (view == 0 && !riding && (his || g_optInertia.load(std::memory_order_relaxed) > 0))
        centred = fixView(c.pose, p, !look && !aims, step, nosed, his ? 1 : 1 - g_head.neck().pace()) || centred;
    centred = centred || nosed;

    neckfx::Settings s;
    s.slideLook = g_neckSlide.load(std::memory_order_relaxed), s.roadLook = g_neckTrack.load(std::memory_order_relaxed);
    s.steerLook = g_neckSteer.load(std::memory_order_relaxed);
    s.lean = g_optLean.load(std::memory_order_relaxed), s.tilt = g_optTilt.load(std::memory_order_relaxed);
    s.push = g_optPush.load(std::memory_order_relaxed), s.bumps = g_optBumps.load(std::memory_order_relaxed);
    s.seatUp = g_optUp.load(std::memory_order_relaxed), s.seatForward = g_optFwd.load(std::memory_order_relaxed);
    s.slideSpeed = g_optSlidePace.load(std::memory_order_relaxed);
    s.steerSpeed = g_optSteerPace.load(std::memory_order_relaxed);
    s.roadSpeed = g_optRoadPace.load(std::memory_order_relaxed);
    s.slideFrom = g_optSlideFrom.load(std::memory_order_relaxed);
    s.smooth = g_optSmooth.load(std::memory_order_relaxed), s.inertia = g_optInertia.load(std::memory_order_relaxed);
    s.velocity = g_optVelocity.load(std::memory_order_relaxed);
    if (g_tuneSaid.load(std::memory_order_relaxed))
        for (size_t i = 0; i < kTunes; i++) {
            const float v = g_tune[i].load(std::memory_order_relaxed);
            if (std::isfinite(v)) s.tune.*kTune[i].at = std::clamp(v, kTune[i].low, kTune[i].high);
        }
    s.rigid = view != 0;
    neckfx::Lean l = g_head.at(p, ms, step, look && !aims, s, g_neckFar.load(std::memory_order_relaxed));
    if (g_inCarAgain.exchange(false, std::memory_order_relaxed)) g_inCarNow = InCar();
    // "Horizon lock: 30%": that share of the car's roll is taken off the seat's view. A car on its side or its roof
    // keeps its own horizon.
    if (view == 0 && !riding)
        l.tiltSide += g_optHorizon.load(std::memory_order_relaxed) * p.right.z * smooth01((p.up.z - 0.3f) / 0.5f);
    const neckfx::Car* const now = g_head.fresh();
    if (now) g_inCarNow.add(l, *now, g_head.neck(), s, off, !look || aims, view);
    // The rider's view: the game's camera is turned to it and moved to its place, and the head's own few millimetres
    // (the push of braking, a knock from below) go on top as in a car.
    bool rode = false;
    if (g_rodeAgain.exchange(false, std::memory_order_relaxed)) g_rider.forget();
    if (riding) {
        const riderfx::Axes bike{p.right.vec(), p.forward.vec(), p.up.vec()};
        const riderfx::Axes game{c.pose.right.vec(), c.pose.forward.vec(), c.pose.up.vec()};
        const neckfx::Vec head{c.pose.at.x - p.at.x + 32.f * float(c.pose.at.sx - p.at.sx),
                               c.pose.at.y - p.at.y + 32.f * float(c.pose.at.sy - p.at.sy), c.pose.at.z - p.at.z};
        // (his own look round: while he looks, and for kLookRestMs after; and his aim, which the mod tells by
        // saying that the head may not turn: the shot goes where the game's own view looks, so the view has to)
        const bool his = !aims && (!g_neckLook.load(std::memory_order_relaxed) ||
                         (known && (looked.now || (looked.at && ms - looked.at < kLookRestMs))));
        riderfx::View v;
        const Head::Kind kind = g_head.kind();
        if (kind == Head::kAgain) v = g_rider.again();
        else {
            if (kind == Head::kBegan) g_rider.restart();
            const bool first = kind == Head::kBegan;
            v = g_rider.step(bike, game, head, first ? neckfx::Vec{} : g_head.moved(), first ? 1 / 60.f : g_head.dt(), his,
                             now && now->teleported, ride);
            if (g_rider.seen().frames % 32 == 0) sayRode(ride.level);
        }
        if (v.changed) {
            c.pose.right.set(v.axes.right), c.pose.forward.set(v.axes.forward), c.pose.up.set(v.axes.up);
            c.pose.at = moved(c.pose.at, v.shift);
            rode = true;
        }
    } else if (g_rider.known()) {
        g_rider.reset();
    }
    const neckfx::Vec mount = view != 0 ? mountShift(c.pose, p, view, g_optBow.load(std::memory_order_relaxed),
                                                         g_optBowUp.load(std::memory_order_relaxed)) : neckfx::Vec{};
    const bool mounted = neckfx::dot(mount, mount) > 1e-8f;
    if (mounted) c.pose.at = moved(c.pose.at, mount);
    g_neckFrames.fetch_add(1, std::memory_order_relaxed);
    const float most = std::max({std::fabs(l.lookSide), std::fabs(l.lookUp), std::fabs(l.tiltSide),
                                 std::fabs(l.moveSide), std::fabs(l.moveUp), std::fabs(l.moveForward)});
    const bool leaning = most > 1e-6f;
    if (!leaning && !centred && !mounted && !rode && !aims) return;  // nothing to add (standing), or not a number
    neckfx::Vec shift;
    if (leaning) {
        neckfx::Vec right, forward = c.pose.forward.vec(), up = c.pose.up.vec();
        neckfx::apply(l, p.right.vec(), p.up.vec(), p.forward.vec(), right, forward, up, shift);
        c.pose.right.set(right), c.pose.forward.set(forward), c.pose.up.set(up);
        c.pose.at = moved(c.pose.at, shift);
    }
    if (aims) aimInside(c.pose, p, w, gun, view, ms, g_head.kind() == Head::kNew ? g_head.dt() : 0.f, g_head.moved());
    if (!sound(c.pose)) return;
    if (gun) sayOut(cam, c.pose.forward.vec());
    memcpy(cam + 0x20, &c.pose, sizeof(Pose));  // (the camera the game is working on: alive and its own)
    raise(g_neckTurn, std::fabs(l.lookSide));
    raise(g_neckLean, std::sqrt(neckfx::dot(shift, shift)));
}

VS_MS_ABI void onFirstPerson(uint8_t* cam) {
    if (!cam || g_headBusy.test_and_set(std::memory_order_acquire)) return;
    const int64_t t0 = perfNow();
    leanCamera(cam);
    g_spentCamera.add(perfNow() - t0);
    g_headBusy.clear(std::memory_order_release);
}

// Our thunk's code: keeps every register the call's target may read, hands the camera (in rsi there) to CALLBACK,
// and jumps on to the game's function with the call's own return address still on the stack.
size_t neckThunk(uint8_t* out, const void* target, const void* callback) {
    uint8_t* p = out;
    const auto put = [&](std::initializer_list<uint8_t> bytes) { for (uint8_t b : bytes) *p++ = b; };
    const auto address = [&](const void* a) { memcpy(p, &a, 8), p += 8; };
    put({0x9C, 0x50, 0x51, 0x52, 0x41, 0x50, 0x41, 0x51, 0x41, 0x52, 0x41, 0x53});  // pushfq; push rax rcx rdx r8-r11
    put({0x48, 0x81, 0xEC, 0x88, 0, 0, 0});                                         // sub rsp, 88h: the stack aligned
    for (int x = 0; x < 6; x++) put({0xF3, 0x0F, 0x7F, uint8_t(0x44 | x << 3), 0x24, uint8_t(0x20 + 16 * x)});
    put({0x48, 0x89, 0xF1, 0x48, 0xB8}), address(callback);  // mov rcx, rsi; mov rax, callback
    put({0xFF, 0xD0});                                                              // call rax
    for (int x = 0; x < 6; x++) put({0xF3, 0x0F, 0x6F, uint8_t(0x44 | x << 3), 0x24, uint8_t(0x20 + 16 * x)});
    put({0x48, 0x81, 0xC4, 0x88, 0, 0, 0});
    put({0x41, 0x5B, 0x41, 0x5A, 0x41, 0x59, 0x41, 0x58, 0x5A, 0x59, 0x58, 0x9D});
    put({0xFF, 0x25, 0, 0, 0, 0}), address(target);                                 // jmp [rip+0]
    return size_t(p - out);
}

// The hook, once a load. NULL when it is in, else why not (plain words, no quotes: it goes into a JSON string).
const char* hookNeck() {
    if (g_neckIn) return nullptr;
    if (g_neckWhy) return g_neckWhy;
    if (!pGameBase || !pMemRead || !pMemWrite || !(pGameVersion || pGameBuildName))
        return g_neckWhy = "ViceHook is too old for the in-car view";
    char said[128];
    if (!knownBuild(said, sizeof(said))) {
        log("the in-car view is known in game build 1.0.2.1 only; ViceHook says this one is %s", said);
        return g_neckWhy = "this game build isn't 1.0.2.1, the one the in-car view is known in";
    }
    auto* base = static_cast<uint8_t*>(pGameBase());
    uint8_t* cell = base + (kFinalizeCall & ~uintptr_t(7));
    uint8_t* const call = base + kFinalizeCall;
    static_assert((kFinalizeCall & 7) <= 3, "the whole call is in one 8-byte cell");
    uint8_t b[8];
    if (!base || !pMemRead(cell, b, 8)) return g_neckWhy = "the game's first-person camera can't be read";
    uint8_t* const at = b + (kFinalizeCall & 7);
    if (memcmp(at, kFinalizeCallBytes, 5) != 0) {
        const bool taken = at[0] == 0xE8 || at[0] == 0xE9;
        log("the in-car view can't be used: %s (%02X %02X %02X %02X %02X)",
            taken ? "another mod works the game's first-person camera already (fp-drivecam, FirstPersonRealism?)"
                  : "the first-person camera isn't where game build 1.0.2.1 has it", at[0], at[1], at[2], at[3], at[4]);
        return g_neckWhy = taken ? "another mod already works the game's first-person camera"
                                 : "the game's first-person camera isn't where build 1.0.2.1 has it";
    }
    for (const uintptr_t rva : {kFinalize, kViewState, kGuidToVehicle}) {
        uint8_t first = 0;
        if (!pMemRead(base + rva, &first, 1) || first == 0xCC || first == 0x00) {
            log("the in-car view can't be used: no function at +0x%llX", static_cast<unsigned long long>(rva));
            return g_neckWhy = "a function the in-car view needs isn't where build 1.0.2.1 has it";
        }
    }
    uint8_t code[192];
    const size_t n = neckThunk(code, base + kFinalize, reinterpret_cast<const void*>(&onFirstPerson));
    uint8_t* thunk = codeNear(call, code, n);  // kept for the life of the process: a thread may be on its way through
    if (!thunk) return g_neckWhy = "no memory near the game for the in-car view";
    memcpy(&g_neckOld, b, 8);
    const int32_t rel = static_cast<int32_t>(thunk - (call + 5));
    memcpy(at + 1, &rel, 4);
    memcpy(&g_neckNew, b, 8);
    if (!swapHead(cell, g_neckNew, g_neckOld)) return g_neckWhy = "the game's code can't be changed";
    g_neckCell = cell, g_neckIn = true;
    log("the in-car view is ready (the game's first-person camera, %s)", said);
    return nullptr;
}

void unhookNeck() {
    g_neckCar.store(nullptr, std::memory_order_release);
    if (!g_neckIn) return;
    g_neckIn = false;
    swapHead(g_neckCell, g_neckOld, g_neckNew);  // only if it's still ours
}

// The component that holds the view (third or first person). Null when it isn't there, as while the game loads.
uint8_t* viewState() {
    auto* base = static_cast<uint8_t*>(pGameBase());
    auto* v = reinterpret_cast<uint8_t* (*)()>(base + kViewState)();
    uint64_t vtable = 0;
    static Peek at;
    return v && peek(at, v, &vtable, 8) && vtable == reinterpret_cast<uint64_t>(base + kViewStateVtable) ? v : nullptr;
}

bool g_viewOurs;          // our request is in the component (script thread)
int32_t g_viewWas;        // the request it had before
ULONGLONG g_viewBackBy;   // giving it back: third person asked for until then

void requestView(uint8_t* view, int32_t mode) {
    int32_t now;
    static Peek at;
    if (peek(at, view + kViewRequest, &now, 4) && now != mode) pMemWrite(view + kViewRequest, &mode, 4);
}

// Each tick after the view was ours: third person first (the game's own "no request" never switches back), then the
// request the component had. True: the game has been asked just now, and still shows first person.
bool giveViewBack(ULONGLONG now) {
    if (!g_viewOurs) return false;
    if (!g_viewBackBy) {
        g_viewBackBy = now + 3000;
        const unsigned frames = static_cast<unsigned>(g_neckFrames.exchange(0));
        log("the in-car view is given back: %u frames, the head turned up to %.0f degrees and moved up to %.0f mm",
            frames, std::atan(g_neckTurn.exchange(0.f)) * 57.29578f, g_neckLean.exchange(0.f) * 1000.f);
        const auto in = [](int at) { return double(g_inCar[at].load(std::memory_order_relaxed)); };
        if (frames >= 64) {
            log("the in-car view's head (view %d, inertia %.0f %%, smoothing %.0f %%): it looked up to %.1f degrees with the "
                "slide and %.1f by inertia, leaned %.0f mm, tilted %.1f degrees, went %.0f mm forward and %.0f back, nodded "
                "%.1f degrees down and %.1f up, bobbed %.1f mm", int(in(kInWhich)), in(kInInertia) * 100, in(kInSmooth) * 100,
                in(kInLook), in(kInSwing), in(kInLean), in(kInTilt), in(kInForward), in(kInBack), in(kInDown), in(kInUp),
                in(kInBob));
            log("the in-car view's frames: %.1f ms, the longest %.0f. The car's nose turned unevenly by %.3f degrees a frame, "
                "the view by %.3f. The car's push changed from one frame to the next by %.2f G across, %.2f along and %.2f "
                "from below. The game's own view was up to %.1f degrees off the nose while he didn't look round",
                in(kInMs), in(kInLongest), in(kInCar), in(kInView), in(kInAcross), in(kInAlong), in(kInFromBelow), in(kInOff));
        }
        // The rider's view on a bike: what it did, and what the game's own did under it, which is what its numbers are
        // to be set from (how much of the lean the game's horizon takes, how far the rider's head goes on the bike)
        const auto rode = [](int at) { return double(g_rode[at].load(std::memory_order_relaxed)); };
        if (rode(kRodeFrames) >= 64) {
            const double deg = 57.29578;
            log("the rider's view on the bike, %.0f frames in %.0f s: the bike leaned up to %.0f degrees at up to %.0f degrees a "
                "second, the horizon took %.0f %% of that at up to %.0f degrees a second; the nose was up to %.0f degrees up or "
                "down; the bike's way was up to %.0f degrees off its nose as the view had it, and the view up to %.1f degrees "
                "behind where it was going to; the camera was moved up to %.0f mm from the game's place", rode(kRodeFrames),
                rode(kRodeSeconds), rode(kRodeLean) * deg, rode(kRodeLeanPace) * deg, rode(kRodeLevel) * 100,
                rode(kRodeRollPace) * deg, rode(kRodeNose) * deg, rode(kRodeSlip) * deg, rode(kRodeBehind) * deg,
                rode(kRodeMoved) * 1000);
            log("  the game's own view under it: its horizon took %.0f %% of the bike's lean, it was up to %.1f degrees off the "
                "bike's heading while he didn't look round, and the rider's head was %.2f to %.2f m to the right of the bike's "
                "middle, %.2f to %.2f m ahead of it and %.2f to %.2f m over it", rode(kRodeGameShare) * 100, rode(kRodeGameOff) * deg,
                rode(kRodeLow), rode(kRodeHigh), rode(kRodeLow + 1), rode(kRodeHigh + 1), rode(kRodeLow + 2), rode(kRodeHigh + 2));
            log("  how unevenly it went, in degrees a frame: the nose's heading %.3f and the view's %.3f, the bike's lean %.3f and "
                "the horizon %.3f", rode(kRodeNoseRough), rode(kRodeHeadingRough), rode(kRodeBikeRough), rode(kRodeHorizonRough));
        }
        for (auto& r : g_rode) r.store(0.f, std::memory_order_relaxed);
        g_rodeAgain.store(true, std::memory_order_relaxed);
        g_inCarAgain.store(true, std::memory_order_relaxed);
    }
    uint8_t* view = viewState();
    int32_t mode = kThird;
    static Peek atMode;
    if (view && !peek(atMode, view + kViewMode, &mode, 4)) view = nullptr;
    if (view && mode != kThird && now < g_viewBackBy) {
        // (the game's cut back out: glided over; only the seat's view and the rider's begin inside his head)
        if (g_viewBackBy - now > 1500)
            viceGlideAllow(g_optView.load(std::memory_order_relaxed) == 0 ? VICE_GLIDE_LEAVE : VICE_GLIDE_EVEN, 300);
        requestView(view, kThird);
        return g_viewBackBy - now > 2600;
    }
    if (view) requestView(view, g_viewWas);
    // (his report, Dec 23, 12:28 AM: "I'm stuck on first person", with the in-car view off and the drift camera
    // unticked. Said in the log from now on, and to the mod, whose drift camera waits for this word before it covers
    // the game's own camera again: under a script camera the game's view may not change at all)
    if (view && mode != kThird) log("the game stayed in first person (view %d) for 3 s after the in-car view was given "
                                    "back: left as it is", static_cast<int>(mode));
    if (pEmit) pEmit("viceunleashed:view", view && mode != kThird ? "{\"ok\":true,\"first\":true,\"back\":true}"
                                                                : "{\"ok\":true,\"first\":false,\"back\":true}");
    g_viewOurs = false, g_viewBackBy = 0;
    return false;
}

void neckTick(Ent car, bool driving, ULONGLONG now) {
    static ULONGLONG sentAt, leftFrom;
    static bool saidFirst, fought;
    static int left;
    // The way in (ViceFlight.h): since when the view is wanted, whether the picture is on its way to his eyes with the
    // game not asked yet, and when the game was asked.
    static ULONGLONG wantFrom, askedAt;
    static bool leading;
    const bool want = driving && g_neckWant.load(std::memory_order_relaxed) &&
                      now - g_neckAt.load(std::memory_order_relaxed) < 1000;
    if (!want) {
        sentAt = 0, saidFirst = false, left = 0, fought = false;
        if (leading) leading = false, viceGlideLeadOff();  // (not wanted after all: the picture goes back out)
        wantFrom = askedAt = 0;
        // The game takes three or four frames to go out of first person, and shows it until then. So the view stays as
        // it is for those: the hood's place, a level horizon on a bike that leans and a head turned into a slide would
        // all be gone in one frame, with the change itself still to come.
        if (!giveViewBack(now) || !driving) g_neckCar.store(nullptr, std::memory_order_release);
        return;
    }
    // Something else that switches the view (his log, Dec 23, 12:23 AM: the game went in and out of first person 348
    // times in 47 s with this plugin asking for it all the while): after the fourth time in three seconds the in-car
    // view stands back, until it is asked for anew (the next car, the menu's switch).
    if (fought) {
        g_neckCar.store(nullptr, std::memory_order_release);
        giveViewBack(now);
        if (sentAt && now - sentAt < 200) return;
        sentAt = now;
        if (pEmit) pEmit("viceunleashed:view", "{\"ok\":false,\"why\":\"something else keeps switching the view\"}");
        return;
    }
    const char* why = hookNeck();
    uint8_t* view = why ? nullptr : viewState();
    if (!why && !view) why = "the game's view can't be found";
    uint8_t* body = nullptr;
    int32_t mode = kThird;
    if (!why) {
        body = static_cast<uint8_t*>(reinterpret_cast<GuidToVehicleFn>(static_cast<uint8_t*>(pGameBase()) +
                                                                       kGuidToVehicle)(&car));
        static Peek atMode;
        peek(atMode, view + kViewMode, &mode, 4);
        // Wanted anew, from third person: the picture sets off for his eyes before the game is asked, so that he is
        // never seen from behind without his head (the seat's view alone: the hood's and the bumper's cameras aren't
        // where his head is, and get the glide after the game's cut).
        if (!wantFrom) {
            wantFrom = now, askedAt = 0;
            // (what the log says of a stay in the view begins here: the last one ran on for a few frames after its lines)
            g_neckFrames.store(0), g_neckTurn.store(0.f), g_neckLean.store(0.f), g_inCarAgain.store(true), g_rodeAgain.store(true);
            leading = mode != kFirstPerson && g_optView.load(std::memory_order_relaxed) == 0 && viceGlideLead(body);
        }
        if (!(leading && mode != kFirstPerson && !viceGlideAsks(wantFrom))) {
            if (!askedAt) askedAt = now, viceGlideAsked(250);
            leading = false;
            if (!g_viewOurs) {
                int32_t was = kNoRequest;
                ask(view + kViewRequest, &was, 4);
                g_viewWas = was == kThird || was == kFirstPerson ? kNoRequest : was;  // (a request some mod left there)
            }
            g_viewOurs = true, g_viewBackBy = 0;
            if (mode != kFirstPerson && now - askedAt < 1500) viceGlideAllow(VICE_GLIDE_ARRIVE, 300);  // (the game's cut)
            requestView(view, kFirstPerson);
        }
    }
    if (body) g_carVouchedAt.store(now, std::memory_order_relaxed);
    g_neckCar.store(body, std::memory_order_release);
    const bool first = mode == kFirstPerson;
    if (first != saidFirst && first && !left) log("the in-car view: the game is in first person");
    const bool changed = first != saidFirst;
    if (changed && !first && !why) {
        if (now - leftFrom > 3000) leftFrom = now, left = 0;
        if (++left >= 4) {
            fought = true;
            log("the in-car view stands back: the game left first person %d times in %u ms with this plugin asking for "
                "it, so something else switches the view", left, static_cast<unsigned>(now - leftFrom));
        }
    }
    saidFirst = first;
    if (!changed && sentAt && now - sentAt < 200) return;
    sentAt = now;
    char json[160];
    if (why) snprintf(json, sizeof(json), "{\"ok\":false,\"why\":\"%s\"}", why);
    else snprintf(json, sizeof(json), "{\"ok\":true,\"first\":%s}", first ? "true" : "false");
    if (pEmit) pEmit("viceunleashed:view", json);
}

// ---- the one camera -----------------------------------------------------------------------------------------------
// The drift camera as one camera: the game's own third-person camera, placed by this plugin on every frame the game
// draws, with the view the mod's rule works out (his "Build it", Dec 23, 12:15 AM, on the research's finding that
// every other game's chase camera moves one camera every drawn frame and none blends: the mod's two script cameras
// are blended by the game, and each blend ends a few milliseconds off its frame, which is the twitch in slow
// driving). The mod says where the view looks from on each of its frames ("viceunleashed:chase": the yaw and how fast it
// turns, the distance, the height, the road's slope, the lens); here the camera is put there from the car's place on
// this very frame, the yaw carried on for the frames the mod wasn't run on. Same angle, distance and height as the
// script cameras had: the camera sits DIST behind the view's direction in the world's axes, HEIGHT up (plus the
// road's rise), and looks at the car's middle AIM up, with no roll.
// And the rule itself worked out here ("rule": 1 in the mod's word; chasefx.h, ruleHere below): his word, Dec 23,
// 1:51 AM, after the in-car view, which is worked out here on every drawn frame and is "super smooth at every
// single speed": the chase cam "has to be like the current perfect chase cam by just using the neck effects physics
// for complete smoothness". The mod's rule, number for number, run on every frame the game draws from the car's
// place on that frame, so nothing has to be carried over the frames the mod isn't run on. The mod's word then
// brings the rule's numbers, a held look, and where its own swing is, to begin from. This is the camera the mod
// asks for; the yaw-and-rate way above is kept for a mod that sends no "rule" (the first one camera, Dec 23).
// The plumbing is the in-car view's: the two follow cameras finish through the same function as the first-person
// one, called from two places (found in FirstPersonRealism by watafoki, MIT, for game build 1.0.2.1; the bytes
// there are checked before anything is changed). Only the camera the game's director shows is touched, in third
// person, while the player drives and the mod asks; coming and going is eased over kChaseEase seconds between the
// game's own place for the camera and ours, so there is no cut either way.
constexpr uintptr_t kFollowCallA = 0x00FBCEB5, kFollowCallB = 0x03223153;  // the follow cameras' calls to kFinalize
const uint8_t kFollowBytesA[5] = {0xE8, 0xB6, 0x00, 0x00, 0x00}, kFollowBytesB[5] = {0xE8, 0x18, 0x9E, 0xD9, 0xFD};
constexpr uintptr_t kDirector = 0x099FECE8;  // a pointer to the gameplay director; the camera that shows at +0x238
constexpr size_t kDirectorActive = 0x238;
constexpr size_t kDirectorFrame = 0x180;     // ... and the frame it made last: the picture, before anything of ours
constexpr uintptr_t kLensStore = 0x053AFAC5;  // vmovss [rcx+50h], xmm0: the frame's field of view, degrees
const uint8_t kLensBytes[5] = {0xC5, 0xFA, 0x11, 0x41, 0x50};
constexpr uint32_t kChaseStaleMs = 400;  // of the game's time: the mod's word older than this is no longer followed
constexpr uint32_t kChaseBreakMs = 250;  // not placed for this long (another camera showed): eased in anew
constexpr float kChaseEase = 0.35f;      // seconds from the game's own camera to ours, and back
constexpr float kChaseAhead = 0.1f;      // the yaw is carried on at its turning speed for this long at most
constexpr float kChaseFar = 60.f;        // metres: further than this from the game's own camera, something is wrong
constexpr float kHeaveMost = 1.5f;       // metres: a boat's camera is never further than this off the height it rides at
constexpr float kChaseGrade = 0.6f;      // (the mod's GRADE_MAX)

struct ChaseView {  // the mod's word
    bool on = false;
    float yaw = 0, rate = 0, dist = 5.5f, height = 1.6f, aim = 0.7f, gx = 0, gy = 0, lens = 0;
    // The rule worked out here (ruleHere below): its numbers as the mod has them, the player's own look (behind, to
    // a side) on top, the car's travel as the mod has it, and a count that changes when the mod began its own swing
    // anew (a respawn): the rule begins anew from the mod's yaw then.
    bool rule = false;
    chasefx::Settings set;
    float look = 0, looks = 0, tvx = 0, tvy = 0;  // (looks: seconds the view takes to swing round to a look; 0: a cut)
    bool soft = false;  // ... and it takes hold bit by bit: the look behind, and back from there (chasefx::Look)
    float glide = 0;  // seconds the distance and the height take to get to what is asked for (0: there at once)
    float heave = 0;  // seconds the camera takes to follow the vehicle's own height: a boat on waves (0: it rides along)
    // The camera keeps out of the world (roomfx.h): wanted, and how high the vehicle's top is over its middle (0: not
    // said; for the arm, which begins over the roof)
    bool walls = false;
    float top = 0, half = 0;  // (and how far its roof goes ahead of its middle and behind, for a view that aims over it)
    int anew = 0;
    // The player's own look (orbitfx.h): the right stick (right, up), what he may do with it now, and its numbers
    float sx = 0, sy = 0;
    orbitfx::Mode orbit = orbitfx::OFF;
    orbitfx::Tune orb;
    uint32_t ms = 0;  // the game's time when it came
};
ChaseView g_chaseView;
std::atomic_flag g_chaseLock = ATOMIC_FLAG_INIT, g_chaseBusy = ATOMIC_FLAG_INIT;
std::atomic<ULONGLONG> g_chaseAt{0}, g_chaseWroteAt{0};  // when the mod last spoke, and when the camera was last placed
std::atomic<uint8_t*> g_chaseCar{nullptr};               // the player's CVehicle while he drives in third person
std::atomic<uint32_t> g_chaseFrames{0}, g_chaseCalls{0}, g_chaseFarOff{0};
std::atomic<float> g_chaseWeight{0.f}, g_chaseLens{0.f}, g_gameLens{0.f};
std::atomic<bool> g_chaseRule{false};  // (for the log: the view is worked out here)
std::atomic<uint32_t> g_lensCalls{0};  // (for the meter: how often the game sets a field of view)
struct CallSite {
    uintptr_t rva;
    const uint8_t* bytes;  // as the game has them
    uint8_t now[5];        // with our thunk
    bool in;
};
CallSite g_follow[2] = {{kFollowCallA, kFollowBytesA, {}, false}, {kFollowCallB, kFollowBytesB, {}, false}};
uint8_t g_lensNow[5];
bool g_chaseIn, g_lensIn;
const char* g_chaseWhy;
struct Chaser {  // (the thread the game works its camera out on)
    float w = 0;
    uint32_t ms = 0;
    bool has = false;
    Pose wrote;
    // the rule worked out here (ruleHere): its state, the game's time and the car's place on the frame before, and
    // the mod's count of new beginnings
    chasefx::Rule rule;
    chasefx::Look look;  // the player's look on top of it, as far round as it has swung
    // Coming in: how far round from that look the view still is (it began where the picture looked, and comes to
    // nothing), seconds that swing takes (0: none under way), and where it began, round from the rule's
    chasefx::Look swing;
    float arrive = 0, arriveFrom = 0;
    bool coming = false;             // ... and the view is still eased over from the game's, which is carried round with it
    // The way in (placeCamera): it waits for the finished frames to be looked at, since WAITMS; meanwhile the vehicle's
    // going (CARGOES, metres a second) and the picture's heading and turning (PICRATE, radians a second) are taken
    // from the frames as they come. WHOLE: it came in whole, the change glided over on the finished frame.
    bool waits = false, whole = false;
    uint8_t* cam = nullptr;  // (the follow camera it was placed in last: the game has two, a walker's and a vehicle's)
    uint32_t waitMs = 0, carMs = 0, picMs = 0;
    int carN = 0, picN = 0;
    Packed carWas{};
    neckfx::Vec carGoes;
    float picYaw = 0, picRate = 0, picRateWas = 0;
    chasefx::Place level;         // the height a boat rides at, without its waves
    chasefx::Place dist, height, aim;  // and how far off and how high the camera is, and looks, on its way to the mod's
    uint32_t ruleMs = 0;
    Packed was{};
    int anew = -1;
    float nose = 0;
    orbitfx::Orbit orbit;  // the player's own look, over the rule's and the looks' (orbitfx.h)
    float lookWas = 0;     // the look asked for on the frame before
    chasefx::Place gun;    // how much of the view is the one for a weapon out (0 to 1)
    roomfx::Fit fit;  // the camera brought in for what is in its way
    uint32_t rigs = 0;
} g_chaser;

// The camera keeps out of the world (roomfx.h). His word, Dec 30, 9:08 PM: "just implement something so the camera
// doesn't clip with the objects around the world. Let's fix that. Spend some time on it." The drift camera (the
// bike's, the boat's and the drag wheelie's are the same one) was put where its rule said, wall or no wall.
// The camera's thread says the arm it wants on every frame (g_rig: from the point looked at, inside the vehicle, up to
// over the roof, and from there to the camera's place); the script's thread, the only one that may ask the game for a
// ray, looks along it on each of its ticks (roomTick) and says what is free (g_room); the camera's thread brings the
// camera in by that, quickly in and gently out. With nothing in the way the place is the rule's own to the last bit.
constexpr float kOverRoof = 0.3f;   // metres over the vehicle's top the arm begins
constexpr float kRoofGuess = 0.5f;  // metres over the point looked at the top is taken to be, when the mod doesn't say
constexpr float kRootLeast = 0.3f;  // metres over the vehicle's middle the mast begins at the least (a car on its roof)
constexpr float kLookPast = 2.f;    // metres past the car's middle the view looks on to, as the camera comes in
// (metres off what is in the way, off what is beside it, a post's width; seconds looked ahead: with the script's
// ticks and the frames as they come in his game, 0.1 let a fast swing within a hand's width of a wall, 0.12 doesn't)
constexpr roomfx::Sizes kChaseRoom{0.35f, 0.45f, 0.6f, 0.12f};
roomfx::Tune g_chaseTune{kChaseRoom};  // (those, and how fast it comes in and goes out, unless the mod says others)
roomfx::Rig g_rig;
roomfx::Room g_room;
std::atomic_flag g_rigLock = ATOMIC_FLAG_INIT, g_roomLock = ATOMIC_FLAG_INIT;
std::atomic<uint32_t> g_roomFrames{0}, g_roomIn{0};  // for the log: frames placed with the look on; with the camera in
std::atomic<float> g_roomLeast{1.f};                 // and the least of its arm it had
roomfx::Room room() {
    while (g_roomLock.test_and_set(std::memory_order_acquire)) {}
    const roomfx::Room r = g_room;
    g_roomLock.clear(std::memory_order_release);
    return r;
}

ChaseView chaseView() {
    while (g_chaseLock.test_and_set(std::memory_order_acquire)) {}
    const ChaseView v = g_chaseView;
    g_chaseLock.clear(std::memory_order_release);
    return v;
}

// From one place to another, metres.
neckfx::Vec between(const Packed& from, const Packed& to) {
    return {to.x - from.x + 32.f * float(to.sx - from.sx), to.y - from.y + 32.f * float(to.sy - from.sy), to.z - from.z};
}

// The view's direction in the world for this frame (radians), by the mod's rule worked out here from the car's place
// now (chasefx.h). It begins where the mod's own swing is (its yaw, less a held look), with the car's travel as the
// mod has it: on the first frame, after a break (another camera showed), and when the mod began its swing anew.
// From then on nothing of the mod's frames is in it but the rule's numbers. The player's look is not in it: that is
// put on top (placeCamera). TOOK: how long the frame was for the rule, 0 when it didn't step (begun, or paused).
constexpr uint32_t kRuleFreshMs = 150;  // the mod's word no older than this is of this moment
float ruleHere(Chaser& k, const ChaseView& v, const Pose& car, uint32_t ms, float step, float* took) {
    const neckfx::Vec f = car.forward.vec();
    if (f.x * f.x + f.y * f.y > 0.01f) k.nose = std::atan2(f.y, f.x);  // (not of a car on its nose or its tail)
    const uint32_t gap = ms - k.ruleMs;
    *took = 0;
    if (!k.rule.begun() || gap > 350 || v.anew != k.anew) {
        k.anew = v.anew, k.ruleMs = ms, k.was = car.at;
        if (v.on && ms - v.ms <= kRuleFreshMs) k.rule.start(v.yaw - v.look, true, v.tvx, v.tvy);
        else k.rule.start(k.nose);
        return k.rule.yaw();
    }
    if (gap == 0) return k.rule.yaw();  // the same frame again, or the game is paused: as it is
    // the time since the last frame: the game's own step, or its timer when a frame was missed in between
    float dt = std::isfinite(step) && step >= 0.0005f && step <= 0.25f ? step : float(gap) * 0.001f;
    if (float(gap) > dt * 1500.f + 1.5f) dt = float(gap) * 0.001f;
    k.ruleMs = ms;
    const neckfx::Vec m = between(k.was, car.at);
    k.was = car.at;
    *took = dt;
    return k.rule.step(k.nose, m.x, m.y, dt, v.set);
}

// Coming in. His word, Dec 31, 1:47 PM, on getting into a car from the foot camera: "it seems to be twitchy and very
// aggressive", while "coming out of the drift camera into the foot camera, it is very smooth". His log of that
// drive: the drift camera comes a tenth of a second to a second after the foot camera lets go, and it came from
// wherever the game's own view looked to behind the car in kChaseEase: a quarter turn in a third of a second when
// he got in at the door, and in one frame when the two looked opposite ways (he walked up to the car's nose). What
// was left of the foot camera's own glide was carried round with that turn.
// Now the view begins looking the way the game's own looks, whatever way that is, so that only its place is eased
// over; and from there it swings round the car to where the rule has it as a held look does (chasefx::Look), in
// kArrive seconds and kArriveTurn more for half a turn, times how long a change of view is set to take over
// glidefx::kSeconds. The camera is the rule's own all the way round: on the car, and out of the walls. While its
// place is still eased over from the game's, the game's view is carried round the car with the swing (placeCamera):
// the picture turns at the swing's own pace from the first frame, with no second turn from one view to the other
// in it.
// With smooth switching off (0), or a mod that says no "looks", it comes in as it did.
//
// His word on that, Dec 31, 5:06 PM: "the foot to drift isnt smooth enought yet". His log of those drives: the swing
// was calm, but the camera's place still went over inside the game's follow camera in kChaseEase, and one frame of
// each had the picture half a metre from where the frame before left it. And when he asked for a look meanwhile
// (the view behind as he backed out of a parking spot, a touch of the right stick), all that was left of the swing
// went at that look's own quick pace: 87 degrees round a boat at 518 degrees a second.
// So now the drift camera comes in WHOLE, on one frame, and that frame is glided over where getting out is: on the
// finished frame (ViceFlight.h, viceChaseFrame), from wherever the picture is, at the speed it has. For that the
// finished frames must be looked at already, and the picture's own going known: the camera waits for it, a few
// frames (kSeenLeastMs; no longer than kArriveWaitMs, after which it comes in the old way; kArriveDeadMs where the
// finished frames aren't looked at at all: the hand-off couldn't be led through this plugin). While it waits it takes
// the vehicle's going and the picture's turning from the frames: the glide sets off from the first, and the swing
// round the car from the second, so that nothing stops or starts as the view changes.
// The swing itself is apart from the player's look now (Chaser::swing): it goes to its end at its own pace whatever
// is asked meanwhile, and a look asked for goes round at that look's pace on top of it.
// His log of Jan 1, 2:46 AM: on a muscle car the picture twitched for a third of a second as it came in, 9 degrees in
// one frame. He was turning the view with the stick just then. The camera began where the picture had looked a frame
// ago, and the stick's turning from nothing. So now it begins where the picture will be on this very frame, and with
// the stick still held it goes on turning as the picture did (orbitfx.h).
constexpr float kArrive = 0.7f, kArriveTurn = 1.f;
constexpr float kArriveLeast = 0.1f;   // radians: nearer than this to where it is going there is no swing to speak of
constexpr uint32_t kSeenLeastMs = 60, kArriveWaitMs = 250;  // of the game's time
constexpr uint32_t kArriveDeadMs = 120;  // ... and no longer than this where the finished frames aren't looked at at all
constexpr float kArriveTimes = 2.f;    // getting in, the change is glided over in this many times the usual length ...
constexpr DWORD kSatMs = 4000;         // ... for this long after he sat down at the wheel; a view come back to: once
constexpr float kTurnsMost = 3.f;      // radians a second: no more of the picture's turning than this is taken on
constexpr float kPlaceLeast = 0.6f;    // seconds a new distance, height or aim takes at the least, once the camera is in
std::atomic<float> g_smoothS{0.f};     // seconds a change of view takes, as the mod says (onSmooth); 0: cuts
std::atomic<float> g_arriveSaid{NAN}, g_arriveTurnSaid{NAN};  // the two as the mod says them, for tuning (onSmooth)
std::atomic<float> g_arriveTimesSaid{NAN};  // ... and kArriveTimes
std::atomic<ULONGLONG> g_satAt{0};     // when he sat down at the wheel (the script's thread)
std::atomic<uint32_t> g_arrived{0};    // for the log: how often it came in with a swing, and the last one
std::atomic<float> g_arrivedRound{0.f}, g_arrivedTook{0.f};
inline float arriveTime(float round, float smooth) {
    const float base = g_arriveSaid.load(std::memory_order_relaxed), turn = g_arriveTurnSaid.load(std::memory_order_relaxed);
    return ((std::isfinite(base) ? std::clamp(base, 0.1f, 3.f) : kArrive) +
            (std::isfinite(turn) ? std::clamp(turn, 0.f, 4.f) : kArriveTurn) * round / 3.14159265f) *
           std::clamp(smooth / glidefx::kSeconds, 0.5f, 2.5f);
}

// The player's look on top of the rule's direction RULE (behind, to a side; the view behind while backing up): how
// far round it is on this frame. It is no cut: swung round to on every drawn frame (chasefx::Look), in about the
// seconds the mod says ("looks"; none: at once, as before Dec 23). While the view is whole it goes to the look
// asked for. Coming from the game's own view it starts where that view looks and swings round from there (above; as
// it was, with smooth switching off: behind the car, or behind as well for the game's own look behind, waiting
// there until the view is whole); going back to the game's own view (the mod stands aside, or is silent) it swings
// to where that view looks first.
float lookHere(Chaser& k, const ChaseView& v, const Pose& game, float rule, float dt, bool wanted, bool begins,
               float turns = 0, float since = 0) {
    const neckfx::Vec g = game.forward.vec();
    const auto along = [&g](float yaw) { return g.x * std::cos(yaw) + g.y * std::sin(yaw); };
    const bool gameLooks = v.look != 0 && along(rule + v.look) > along(rule);  // (the game's own view looks that way too)
    const float smooth = g_smoothS.load(std::memory_order_relaxed);
    const float lean = chasefx::wrap(rule - k.nose);
    float to = v.look;
    if (!wanted) {
        to = gameLooks ? v.look : 0.f;
        k.coming = false;
    } else if (smooth > 0 && v.looks > 0) {
        if (begins) {
            // where the picture looks (GAME, SINCE seconds ago; TURNS: and how it turns, radians a second), round from
            // the rule's (a view that looks straight down looks no way). The look asked for is there from the first
            // frame; what is between it and the picture is the swing in.
            const bool flat = g.x * g.x + g.y * g.y > 0.04f;
            const float from = flat ? chasefx::wrap(std::atan2(g.y, g.x) + turns * since - rule) : gameLooks ? v.look : 0.f;
            const float round = std::fabs(chasefx::wrap(from - to));
            k.look.set(to);
            k.arrive = round > 0.003f || std::fabs(turns) > 0.02f ? arriveTime(round, smooth) : 0.f;
            // (straight across, the view goes on round the side it already leans to, as a look does)
            float off = chasefx::wrap(from - to);
            if (round > 3.14159265f - 0.05f) off = lean >= 0 ? -round : round;
            k.swing.set(k.arrive > 0 ? off : 0.f, k.arrive > 0 ? turns : 0.f);
            k.arriveFrom = from, k.coming = true;
            if (round > kArriveLeast) {
                g_arrivedRound.store(round, std::memory_order_relaxed), g_arrivedTook.store(k.arrive, std::memory_order_relaxed);
                g_arrived.fetch_add(1, std::memory_order_relaxed);
            }
        }
        if (k.w >= 1) k.coming = false;
    } else if (!(k.w >= 1)) {
        if (begins) k.look.set(gameLooks ? v.look : 0.f), k.swing.set(0), k.arrive = 0;
        to = k.look.at();
        k.coming = false;
    }
    // (the swing in goes on to its end, wanted or not: it ends where its own spring says it is there)
    if (k.arrive > 0) {
        if (dt > 0) k.swing.step(0, k.arrive, dt, lean);
        if (k.swing.at() == 0 && k.swing.rate() == 0) k.arrive = 0;
    }
    if (!(v.looks > 0)) return k.look.set(to), k.look.at() + k.swing.at();
    // (straight across with nothing else to go by, the look goes on round the side the view already leans to)
    return (dt > 0 ? k.look.step(to, v.looks, dt, lean, v.soft) : k.look.at()) + k.swing.at();
}

// The player's own look, and his aim (orbitfx.h). With the stick left alone and no weapon out nothing here changes OFF
// or F. Otherwise the camera is on an arm as long as the rule's behind the point the view turns about: the one the rule
// looks at, or with a weapon out one over the roof, so that the middle of the picture, where the game aims, isn't on
// his own car. The game takes a shot's way from this very camera (ViceHook mods that looked found it so), which is why
// it is turned here, before the game finishes it, and not on the finished frame.
constexpr float kOrbitLow = -50, kOrbitHigh = 12, kGunLow = -40, kGunHigh = 35;  // degrees the view may look up
constexpr float kOrbitSteep = 48;         // and the most it looks up on a hill, from the level
constexpr float kOrbitFloor = 0.1f, kOrbitFloorBoat = 0.8f;  // metres over the vehicle's middle: the camera is no lower
constexpr float kGunIn = 0.6f;            // seconds the view takes to the one for a weapon out, and back
constexpr uint32_t kStickFreshMs = 150;   // the stick as the mod said it longer ago than this is a stick let go of
std::atomic<bool> g_outHeld{false};
// How much of it is in the view now: 0, and nothing was changed.
float orbitHere(Chaser& k, const ChaseView& v, bool wanted, bool begins, uint32_t ms, float dt, neckfx::Vec& aim,
                neckfx::Vec& off, neckfx::Vec& f) {
    const orbitfx::Mode mode = wanted && v.rule ? v.orbit : orbitfx::OFF;
    const float to = mode >= orbitfx::GUN ? 1.f : 0.f;
    if (begins) k.orbit.reset(), k.gun.set(to);
    const float was = std::clamp(k.gun.at(), 0.f, 1.f);
    float g = k.gun.step(to, kGunIn, dt);
    if (std::fabs(g - to) < 5e-4f) k.gun.set(to), g = to;
    g = std::clamp(g, 0.f, 1.f);
    const neckfx::Vec arm = aim + off * -1.f;
    const float length = std::sqrt(neckfx::dot(arm, arm));
    const auto rise = [&v](float yaw) {  // the road's, for each metre along YAW
        return std::clamp(v.gx * std::cos(yaw) + v.gy * std::sin(yaw), -kChaseGrade, kChaseGrade);
    };
    orbitfx::In in;
    in.yaw = std::atan2(f.y, f.x), in.pitch = std::asin(std::clamp(f.z, -1.f, 1.f));
    const float tip = v.orb.level * orbitfx::kDeg + std::atan(rise(in.yaw)) - in.pitch;
    in.pitch += tip * g, in.carry = tip * (g - was);
    if (mode < orbitfx::GUN && g < was) in.keep = g / was;
    if (ms - v.ms <= kStickFreshMs) in.sx = v.sx, in.sy = v.sy;
    in.mode = mode, in.speed = std::hypot(v.tvx, v.tvy);
    const bool gun = mode >= orbitfx::GUN;
    // (up and down is meant from the road he is on)
    const float hill = std::atan(rise(k.orbit.active() ? k.orbit.yaw() : in.yaw));
    in.low = (gun ? kGunLow : kOrbitLow) * orbitfx::kDeg + hill;
    // (steeper up than that the camera, low behind him, would come into the vehicle)
    in.high = std::min((gun ? kGunHigh : kOrbitHigh) * orbitfx::kDeg + hill, kOrbitSteep * orbitfx::kDeg);
    const float roof = v.top > 0 ? v.top : v.aim + kRoofGuess, over = std::max(aim.z, roof + v.orb.lift);
    const float pivot = aim.z + (over - aim.z) * g, overRoof = std::max(off.z, roof + kOverRoof);
    if (k.fit.mast() < 0.999f) {  // (under a low roof the view isn't taken from higher than there is room)
        const float root = std::max(aim.z, kRootLeast), room = root + (overRoof - root) * k.fit.mast();
        in.low = std::max(in.low, std::min(-std::asin(std::clamp((room - pivot) / length, -0.2f, 1.f)), in.pitch));
    }
    k.orbit.step(in, dt, v.orb);
    g_outHeld.store(k.orbit.held(), std::memory_order_relaxed);
    if (!k.orbit.active() && !(g > 0)) return 0;
    const float yaw = k.orbit.active() ? k.orbit.yaw() : in.yaw, up = k.orbit.active() ? k.orbit.pitch() : in.pitch;
    // (aiming up or down over a long roof, the view turns about a point higher over it: the shot clears both its ends)
    const float steep = std::fabs(std::tan(up - std::atan(rise(yaw)))) * v.half - v.orb.lift;
    const float high = std::max(aim.z, over + std::clamp(steep, 0.f, 4.f));
    const neckfx::Vec about = aim * (1 - g) + neckfx::Vec{0, 0, high} * g;
    // No lower than a little over the road, wherever round the car it is; and while it is brought in for something in
    // its way, higher by that: its arm begins over the roof and mustn't come down through the car
    const float flat = off.z + std::hypot(off.x, off.y) * rise(std::atan2(f.y, f.x));
    float floor = std::min(v.heave > 0 ? kOrbitFloorBoat : kOrbitFloor, flat) - length * std::cos(up) * rise(yaw);
    if (!k.fit.whole()) floor += std::max(overRoof - floor, 0.f) * (1 - k.fit.arm());
    const orbitfx::Spot s = orbitfx::spot(yaw, up, about.x, about.y, about.z, length, floor);
    aim = about, off = {s.x, s.y, s.z}, f = {s.fx, s.fy, s.fz};
    return std::max(k.orbit.mix(), g);
}

void placeCamera(uint8_t* cam) {
    auto* base = static_cast<uint8_t*>(pGameBase());
    Chaser& k = g_chaser;
    g_chaseCalls.fetch_add(1, std::memory_order_relaxed);
    const ChaseView v = chaseView();
    uint8_t* car = g_chaseCar.load(std::memory_order_acquire);
    uint32_t ms;
    float step;
    memcpy(&ms, base + kGameMs, 4), memcpy(&step, base + kGameStep, 4);
    const bool wanted = v.on && car && ms - v.ms <= kChaseStaleMs;
    const auto none = [&k] {
        // (a look begins from the game's own view)
        k.w = 0, k.has = false, k.look.set(0), k.swing.set(0), k.arrive = 0, k.coming = false, k.whole = false;
        g_chaseWeight.store(0.f, std::memory_order_relaxed);
    };
    if (!car || (!wanted && !(k.w > 0))) return k.waits = false, none();
    // only the camera the game shows (not in a cutscene, not the other follow camera)
    uint64_t director = 0, active = 0;
    static Peek atActive, atCamera, atCar;  // (one thread at a time: onFollow's guard)
    if (!carVouched()) atCar = Peek{};
    memcpy(&director, base + kDirector, 8);  // (a cell of the game's own image, read when the hooks went in)
    if (director < 0x10000 || !peek(atActive, reinterpret_cast<uint8_t*>(director) + kDirectorActive, &active, 8) ||
        active != reinterpret_cast<uint64_t>(cam))
        return;
    Pose game, p;
    if (!peek(atCamera, cam + 0x20, &game, sizeof(game)) || !sound(game)) return;
    if (k.has && memcmp(&game, &k.wrote, sizeof(Pose)) == 0) return;  // ours already: the second call of a frame
    if (ms - k.ms > kChaseBreakMs)
        k.w = 0, k.rule.reset(), k.look.set(0), k.swing.set(0), k.arrive = 0, k.coming = false, k.waits = k.whole = false;
    k.ms = ms;
    const bool begins = !(k.w > 0);
    const float dt = step > 0 ? std::min(step, 0.1f) : 0.f;
    if (!peek(atCar, car + 0x40, &p, sizeof(p)) || !sound(p)) return k.waits = false, none();
    // The way in (above lookHere): whole, once the finished frames are looked at and the picture's going is known.
    Pose pic = game;  // the picture as it is: the game's own follow camera, or better the frame its director made last
    float turns = 0, apart = 0;
    if (begins && wanted && g_smoothS.load(std::memory_order_relaxed) > 0 && v.rule && v.looks > 0) {
        if (!k.waits) k.waits = true, k.waitMs = ms, k.carN = k.picN = 0, k.carGoes = {}, k.picRate = k.picRateWas = 0;
        const auto since = [&](uint32_t was) {  // seconds since the frame at WAS
            const float gap = float(ms - was) * 0.001f;
            return std::isfinite(step) && step >= 0.0005f && step <= 0.25f && gap < step * 1.5f + 0.0015f ? step : gap;
        };
        if (k.carN > 0 && ms != k.carMs) {
            neckfx::Vec went = between(k.carWas, p.at) * (1 / since(k.carMs));
            if (!(neckfx::dot(went, went) < 90.f * 90.f)) went = {};  // (put somewhere else: that is no going)
            k.carGoes = k.carN > 1 ? (k.carGoes + went) * 0.5f : went;
        }
        if (k.carN == 0 || ms != k.carMs) k.carWas = p.at, k.carMs = ms, k.carN++;
        static Peek atShown;
        Pose shown;
        bool has = false;
        if (peek(atShown, reinterpret_cast<uint8_t*>(director) + kDirectorFrame, &shown, sizeof(shown)) && sound(shown)) {
            const neckfx::Vec off = between(p.at, shown.at), f = shown.forward.vec();
            has = neckfx::dot(off, off) < kChaseFar * kChaseFar && f.x * f.x + f.y * f.y > 0.04f;
        }
        if (has) {
            const neckfx::Vec f = shown.forward.vec();
            const float heading = std::atan2(f.y, f.x);
            if (k.picN > 0 && ms != k.picMs)
                k.picRateWas = k.picRate, k.picRate = chasefx::wrap(heading - k.picYaw) / since(k.picMs);
            if (k.picN == 0 || ms != k.picMs) k.picYaw = heading, k.picMs = ms, k.picN++;
            pic = shown;
            apart = std::acos(std::clamp(neckfx::dot(f, game.forward.vec()), -1.f, 1.f));
        } else {
            k.picN = 0;
        }
        const unsigned seen = viceGlideSeen();
        if (!(seen >= kSeenLeastMs && k.carN >= 3) && ms - k.waitMs < (seen ? kArriveWaitMs : kArriveDeadMs)) return none();
        k.whole = seen >= kSeenLeastMs;
        // (its turning, where two frames in a row agree on it: a picture that cut in between turned at no speed)
        if (k.whole && k.picN >= 3 &&
            std::fabs(k.picRate - k.picRateWas) < 0.35f + 0.5f * std::max(std::fabs(k.picRate), std::fabs(k.picRateWas)))
            turns = std::clamp((k.picRate + k.picRateWas) / 2, -kTurnsMost, kTurnsMost);
        if (!k.whole) pic = game;
    } else if (begins) {
        k.whole = false;
    }
    k.waits = false;
    if (begins && k.whole) k.w = 1;  // (whole: the change is glided over on the finished frame)
    else k.w = std::clamp(k.w + (wanted ? dt : -dt) / kChaseEase, 0.f, 1.f);
    if (!(k.w > 0)) return none();
    // where the mod's rule has the camera: behind the view's direction, in the world's axes, from the car's place now
    const float age = std::min(float(ms - v.ms) / 1000.f, kChaseAhead);
    float yaw = v.yaw + v.rate * age, took = 0;
    if (v.rule) {
        yaw = ruleHere(k, v, p, ms, step, &took);
        // (a look behind takes the view over from wherever the stick has turned it, and goes on from there the short
        // way; so does any other look that comes while the view is on its way back from the stick's)
        float round, turning;
        if (!begins && wanted && (v.orbit == orbitfx::OFF || (!k.orbit.held() && v.look != k.lookWas)) &&
            k.orbit.give(&round, &turning))
            k.look.set(k.look.at() + round, k.look.rate() + turning);
        k.lookWas = v.look;
        yaw += lookHere(k, v, pic, yaw, took, wanted, begins, turns, dt);
    } else {
        k.rule.reset(), k.look.set(0), k.swing.set(0), k.arrive = 0;
    }
    g_chaseRule.store(v.rule, std::memory_order_relaxed);
    // (the distance, the height and the aim: there at once as it comes in; after that a new one is gone to, in the
    // mod's time for it, or kPlaceLeast where it says none: a vehicle measured anew is no hop)
    const float glide = v.rule && !begins ? (v.glide > 0 ? v.glide : kPlaceLeast) : 0.f;
    const float d = k.dist.step(v.dist, glide, took), height = k.height.step(v.height, glide, took);
    const float aimUp = k.aim.step(v.aim, glide, took);
    neckfx::Vec off{-d * std::cos(yaw), -d * std::sin(yaw), 0};
    off.z = height + std::clamp(v.gx * off.x + v.gy * off.y, -kChaseGrade * d, kChaseGrade * d);
    // A boat goes up and down with every wave, and rolls. The camera, and the point it looks at, keep to the height it
    // rides at instead: a spring behind the boat's own, never further off it than kHeaveMost. So the horizon is still
    // and the boat is what moves in the picture. (Not for a car: v.heave is 0, and nothing below differs.)
    const bool steady = v.heave > 0;
    if (!steady || begins || std::fabs(k.level.at() - p.at.z) > 10.f) k.level.set(p.at.z);
    const float behind = steady ? k.level.step(p.at.z, v.heave, took) - p.at.z : 0.f;
    neckfx::Vec aim = steady ? neckfx::Vec{0, 0, aimUp} : p.up.vec() * aimUp;
    neckfx::Vec f = neckfx::unit(aim + off * -1.f);  // at the car's middle, AIM up
    const float own = orbitHere(k, v, wanted, begins, ms, took, aim, off, f);  // the player's own look, and his aim
    const float heave = steady ? kHeaveMost * std::tanh(behind / kHeaveMost) : 0.f;
    off.z += heave;
    // The world in the way (roomfx.h). With nothing in it, nothing below changes OFF or F.
    const roomfx::Room found = room();
    if (begins) k.fit.reset(found.count);  // (what was found for the drive before isn't this one's)
    k.fit.step(found, dt, v.walls && wanted, g_chaseTune.pace());
    if (v.walls || !k.fit.whole()) {
        roomfx::Rig g;
        g.root = {aim.x, aim.y, std::max(aim.z, kRootLeast) + heave};
        g.top = {0, 0, std::max({height, (v.top > 0 ? v.top : aimUp + kRoofGuess) + kOverRoof, g.root.z - heave}) + heave};
        g.place = {off.x, off.y, off.z};
        const neckfx::Vec r = neckfx::unit(neckfx::cross(f, neckfx::Vec{0, 0, 1}));
        g.right = {r.x, r.y, r.z};
        g.mast = k.fit.mast(), g.arm = k.fit.arm(), g.count = ++k.rigs;
        g_roomFrames.fetch_add(1, std::memory_order_relaxed);
        if (v.walls) {
            while (g_rigLock.test_and_set(std::memory_order_acquire)) {}
            g_rig = g;
            g_rigLock.clear(std::memory_order_release);
        }
        if (!k.fit.whole()) {
            const roomfx::Vec c = k.fit.place(g);
            off = {c.x, c.y, c.z};
            if (own > 0) {  // (pushed down by a low ceiling as he looks down from over the roof: not into the roof)
                const float out = std::hypot(off.x, off.y) - std::max(v.half, 1.f);
                const float over = std::clamp(1 - out / 1.5f, 0.f, 1.f) * own;
                off.z += std::max((v.top > 0 ? v.top : aimUp + kRoofGuess) + 0.12f - off.z, 0.f) * over;
            }
            // (the view looks on past the car's middle: it doesn't turn straight down as the camera comes over the roof)
            // (the player's own view looks where he turned it, whatever is in the camera's way)
            const neckfx::Vec past = neckfx::unit(aim + neckfx::Vec{0, 0, heave} + off * -1.f + f * kLookPast);
            f = own > 0 ? neckfx::unit(past * (1 - own) + f * own) : past;
            g_roomIn.fetch_add(1, std::memory_order_relaxed);
            if (k.fit.arm() < g_roomLeast.load(std::memory_order_relaxed))
                g_roomLeast.store(k.fit.arm(), std::memory_order_relaxed);
        }
    }
    const Packed ours = moved(p.at, off);
    const neckfx::Vec gap = between(game.at, ours);
    if (!(neckfx::dot(gap, gap) < kChaseFar * kChaseFar)) {
        g_chaseFarOff.fetch_add(1, std::memory_order_relaxed);
        return none();
    }
    // Coming and going is eased between the game's own view and ours. Not while the two look opposite ways (a look
    // behind): there is nothing to ease between them, so ours stays whole until the look has swung back.
    // Coming in softly (above lookHere), the game's view is the one eased from, carried round the car by as far as
    // ours has swung since it came: FROM, and FROMAT its place.
    neckfx::Vec from = game.forward.vec(), over = gap;
    Packed fromAt = game.at;
    if (k.coming && k.w < 1) {
        const float by = chasefx::wrap(k.look.at() + k.swing.at() - k.arriveFrom), c = std::cos(by), s = std::sin(by);
        const auto round = [c, s](neckfx::Vec a) { return neckfx::Vec{a.x * c - a.y * s, a.x * s + a.y * c, a.z}; };
        from = round(from);
        fromAt = moved(p.at, round(between(p.at, game.at)));
        over = between(fromAt, ours);
    }
    float e = k.w * k.w * (3 - 2 * k.w);
    if (neckfx::dot(from, f) < -0.5f && (begins || e > 0.98f || !k.orbit.held())) e = 1, k.w = 1;
    if (e < 1) f = neckfx::unit(from * (1 - e) + f * e);
    const neckfx::Vec right = neckfx::unit(neckfx::cross(f, neckfx::Vec{0, 0, 1}));
    Pose out = game;
    out.right.set(right), out.forward.set(f), out.up.set(neckfx::cross(right, f));
    out.at = e < 1 ? moved(fromAt, over * e) : ours;
    if (!sound(out)) return none();
    memcpy(cam + 0x20, &out, sizeof(Pose));  // (the camera the game is working on: alive and its own)
    k.wrote = out, k.has = true;
    const float lens = v.lens * (1 + (std::clamp(v.orb.zoom, 0.3f, 1.f) - 1) * std::clamp(k.gun.at(), 0.f, 1.f));
    sayOut(cam, f);
    {
        // the finished frame's side of it (ViceFlight.h): this frame as it is, and whether the view changes on it
        ViceChaseFrame c{};
        memcpy(c.pose, &out, sizeof(Pose));
        c.lens = lens >= 20 && lens <= 120 ? lens : 0.f, c.ms = ms;
        c.whole = k.whole && wanted && e >= 1, c.arrives = begins && c.whole;
        c.watch = !begins && c.whole && k.cam && k.cam != cam;
        k.cam = cam;
        const float times = g_arriveTimesSaid.load(std::memory_order_relaxed);
        c.times = GetTickCount64() - g_satAt.load(std::memory_order_relaxed) < kSatMs
                      ? (std::isfinite(times) ? std::clamp(times, 0.5f, 4.f) : kArriveTimes) : 1.f;
        // (as it comes in it goes as the vehicle does, and round it with the swing)
        const float round = c.arrives ? k.swing.rate() : 0.f;
        c.goes[0] = k.carGoes.x - round * off.y, c.goes[1] = k.carGoes.y + round * off.x, c.goes[2] = k.carGoes.z;
        c.off = apart * 57.29578f;
        viceChaseFrame(c);
    }
    g_chaseLens.store(lens, std::memory_order_relaxed), g_chaseWeight.store(e, std::memory_order_relaxed);
    g_chaseWroteAt.store(GetTickCount64(), std::memory_order_relaxed);
    g_chaseFrames.fetch_add(1, std::memory_order_relaxed);
}

// Behind an aircraft. Its camera (ViceFlight.cpp) is worked out on the finished frame, which isn't what the game aims
// from: with a weapon out it lets go, softly, and the game's own follow camera under it is turned here as the drift camera
// is, about a point over the aircraft, as far off as the game has it. GUN is how much of the view that is.
struct AirAim {
    orbitfx::Orbit orbit;
    chasefx::Place gun, far_;
    uint8_t* craft = nullptr;
    Pose wrote{};
    Packed was{};
    uint32_t ms = 0;
    float nose = 0, off = 0, speed = 0;
    bool in = false, has = false;
} g_airAim;
constexpr float kAirIn = 0.9f, kAirLow = -60, kAirHigh = 30, kAirLevel = -6, kAirClear = 1.2f;
void aimAir(uint8_t* cam) {
    AirAim& k = g_airAim;
    const auto off = [&k] { k.in = k.has = false; };
    uint8_t* const craft = g_airCar.load(std::memory_order_acquire);
    if (!craft) return off();
    auto* base = static_cast<uint8_t*>(pGameBase());
    const AimWord w = aimWord();
    uint32_t ms;
    float step;
    memcpy(&ms, base + kGameMs, 4), memcpy(&step, base + kGameStep, 4);
    const bool gun = w.air && w.mode >= orbitfx::GUN && ms - w.ms <= kAimStaleMs;
    if (!gun && !k.in) return;
    uint64_t director = 0, active = 0;
    static Peek atActive, atCamera, atCar;  // (one thread at a time: onFollow's guard)
    if (!carVouched()) atCar = Peek{};
    memcpy(&director, base + kDirector, 8);
    if (director < 0x10000 || !peek(atActive, reinterpret_cast<uint8_t*>(director) + kDirectorActive, &active, 8) ||
        active != reinterpret_cast<uint64_t>(cam))
        return;
    Pose game, p;
    if (!peek(atCamera, cam + 0x20, &game, sizeof(game)) || !sound(game) || !peek(atCar, craft + 0x40, &p, sizeof(p)) || !sound(p))
        return off();
    if (k.has && memcmp(&game, &k.wrote, sizeof(Pose)) == 0) return;  // (the second call of a frame)
    const neckfx::Vec to = between(p.at, game.at), f = game.forward.vec();  // (the camera from the aircraft)
    const float away = -neckfx::dot(to, f);
    if (!(f.x * f.x + f.y * f.y > 1e-3f) || !(away > 1) || !(neckfx::dot(to, to) < kChaseFar * kChaseFar)) return off();
    const bool begins = !k.in || k.craft != craft || ms - k.ms > kChaseBreakMs;
    const float dt = begins || ms == k.ms ? 0.f : step > 0 ? std::min(step, 0.1f) : 0.f;
    if (begins) {
        if (!gun) return off();
        k = AirAim(), k.in = true, k.craft = craft, k.far_.set(away);
    } else if (dt > 0) {
        const neckfx::Vec went = between(k.was, p.at);
        k.speed = std::min(std::sqrt(neckfx::dot(went, went)) / dt, 200.f);
    }
    k.ms = ms, k.was = p.at;
    const float was = std::clamp(k.gun.at(), 0.f, 1.f), want = gun ? 1.f : 0.f;
    float g = k.gun.step(want, kAirIn, dt);
    if (std::fabs(g - want) < 5e-4f) k.gun.set(want), g = want;
    g = std::clamp(g, 0.f, 1.f);
    // the view without his look: from the game's own, which the same stick turns, to one behind the nose
    if (p.forward.x * p.forward.x + p.forward.y * p.forward.y > 0.06f) k.nose = std::atan2(p.forward.y, p.forward.x);
    orbitfx::In in;
    const float yaw0 = std::atan2(f.y, f.x), pitch0 = std::asin(std::clamp(f.z, -1.f, 1.f));
    k.off += chasefx::wrap(k.nose - yaw0 - k.off);  // (the short way at first, and then whichever way it has gone)
    in.yaw = yaw0 + k.off * g;
    const float tip = kAirLevel * orbitfx::kDeg - pitch0;
    in.pitch = pitch0 + tip * g, in.carry = tip * (g - was);
    if (!gun && g < was) in.keep = g / was;
    in.mode = gun ? w.mode : orbitfx::LOOK, in.over = !gun, in.speed = k.speed;
    if (gun && ms - w.ms <= kAimStickMs) in.sx = w.sx, in.sy = w.sy;
    in.low = kAirLow * orbitfx::kDeg, in.high = kAirHigh * orbitfx::kDeg;
    k.orbit.step(in, dt, w.orb);
    if (!gun && !k.orbit.active() && !(g > 0)) return off();
    const float yaw = k.orbit.active() ? k.orbit.yaw() : in.yaw, up = k.orbit.active() ? k.orbit.pitch() : in.pitch;
    const neckfx::Vec about = (to + f * away) * (1 - g) + neckfx::Vec{0, 0, (w.top > 0 ? w.top : 2.f) + w.orb.lift} * g;
    const float ground = w.high >= 0 ? std::min(kAirClear - w.high, to.z) : -1e3f;
    const orbitfx::Spot s = orbitfx::spot(yaw, up, about.x, about.y, about.z, k.far_.step(away, 0.4f, dt), ground);
    Pose out = game;
    const neckfx::Vec look{s.fx, s.fy, s.fz}, right = neckfx::unit(neckfx::cross(look, neckfx::Vec{0, 0, 1}));
    // (the game's own roll, if its camera has one, goes as the view comes)
    const neckfx::Vec r0 = neckfx::unit(neckfx::cross(f, neckfx::Vec{0, 0, 1})), side = game.right.vec(), u = neckfx::cross(right, look);
    const float roll = std::atan2(neckfx::dot(side, neckfx::cross(r0, f)), neckfx::dot(side, r0)) * (1 - g);
    out.forward.set(look), out.right.set(right * std::cos(roll) + u * std::sin(roll)), out.up.set(u * std::cos(roll) + right * -std::sin(roll));
    out.at = moved(p.at, neckfx::Vec{s.x, s.y, s.z});
    if (!sound(out)) return off();
    memcpy(cam + 0x20, &out, sizeof(Pose));  // (the camera the game is working on: alive and its own)
    k.wrote = out, k.has = true;
    if (gun) sayOut(cam, look);
}

VS_MS_ABI void onFollow(uint8_t* cam) {
    if (!cam || g_chaseBusy.test_and_set(std::memory_order_acquire)) return;
    const int64_t t0 = perfNow();
    placeCamera(cam);
    if (!g_chaseCar.load(std::memory_order_relaxed)) aimAir(cam);
    g_spentCamera.add(perfNow() - t0);
    g_chaseBusy.clear(std::memory_order_release);
}

// The lens: the game's own field of view for the frame, on its way into the frame. While the camera is placed here
// it is the mod's (cam_fov), eased with the camera's place; otherwise it goes through as it comes.
VS_MS_ABI float onLens(float fov) {
    g_lensCalls.fetch_add(1, std::memory_order_relaxed);
    const float e = g_chaseWeight.load(std::memory_order_relaxed);
    if (!(e > 0) || !(fov > 1 && fov < 170)) return fov;
    if (GetTickCount64() - g_chaseWroteAt.load(std::memory_order_relaxed) > 150) return fov;
    const float want = g_chaseLens.load(std::memory_order_relaxed);
    if (!(want >= 20 && want <= 120)) return fov;
    g_gameLens.store(fov, std::memory_order_relaxed);
    return fov + (want - fov) * e;
}

// The lens's thunk, jumped to from the store itself: every register kept but xmm0, which onLens answers in; then the
// store as the game has it, and back to what follows it. (The stack is lined up here: a jump in the middle of a
// function comes with it anyhow.)
size_t lensThunk(uint8_t* out, const void* back) {
    uint8_t* p = out;
    const auto put = [&](std::initializer_list<uint8_t> bytes) { for (uint8_t b : bytes) *p++ = b; };
    const auto address = [&](const void* a) { memcpy(p, &a, 8), p += 8; };
    put({0x9C, 0x50, 0x51, 0x52, 0x41, 0x50, 0x41, 0x51, 0x41, 0x52, 0x41, 0x53});  // pushfq; push rax rcx rdx r8-r11
    put({0x55, 0x48, 0x89, 0xE5, 0x48, 0x83, 0xE4, 0xF0, 0x48, 0x83, 0xEC, 0x70});  // push rbp; mov rbp, rsp; and rsp, -16; sub rsp, 70h
    for (int x = 1; x < 6; x++) put({0xF3, 0x0F, 0x7F, uint8_t(0x44 | x << 3), 0x24, uint8_t(0x10 + 16 * x)});
    put({0x48, 0xB8}), address(reinterpret_cast<const void*>(&onLens));              // mov rax, onLens
    put({0xFF, 0xD0});                                                              // call rax
    for (int x = 1; x < 6; x++) put({0xF3, 0x0F, 0x6F, uint8_t(0x44 | x << 3), 0x24, uint8_t(0x10 + 16 * x)});
    put({0x48, 0x89, 0xEC, 0x5D});                                                  // mov rsp, rbp; pop rbp
    put({0x41, 0x5B, 0x41, 0x5A, 0x41, 0x59, 0x41, 0x58, 0x5A, 0x59, 0x58, 0x9D});
    for (uint8_t b : kLensBytes) *p++ = b;                                          // vmovss [rcx+50h], xmm0
    put({0xFF, 0x25, 0, 0, 0, 0}), address(back);                                   // jmp [rip+0]
    return size_t(p - out);
}

// Five bytes of the game's code changed from HAVE to WANT while the game's threads may be running them. In one
// 8-byte cell it is one atomic write. Across two, a thread could come by between the two writes and run half of each:
// so the first two bytes become a jump to itself first (a thread that comes by waits there), then the far cell is
// written, then the near one, which lets the waiting thread go on into the whole new five bytes.
bool swapFive(uint8_t* at, const uint8_t* have, const uint8_t* want) {
    const size_t off = reinterpret_cast<uintptr_t>(at) & 7;
    uint8_t* const cell = at - off;
    const auto with = [](uint64_t v, size_t from, const uint8_t* bytes, size_t n) {
        memcpy(reinterpret_cast<uint8_t*>(&v) + from, bytes, n);
        return v;
    };
    if (memcmp(at, have, 5) != 0) return false;
    uint64_t a, b;
    memcpy(&a, cell, 8);
    if (off <= 3) return swapHead(cell, with(a, off, want, 5), a);
    if (off == 7) return false;  // (one byte in the near cell: no room for the wait. None of ours is so)
    memcpy(&b, cell + 8, 8);
    const size_t head = 8 - off;
    const uint8_t wait[2] = {0xEB, 0xFE};
    const uint64_t held = with(a, off, wait, 2);
    if (!swapHead(cell, held, a)) return false;
    if (!swapHead(cell + 8, with(b, 0, want + head, 5 - head), b)) return swapHead(cell, a, held), false;
    return swapHead(cell, with(a, off, want, head), held);
}

void unhookChase() {
    g_chaseCar.store(nullptr, std::memory_order_release);
    if (!pGameBase) return;
    auto* base = static_cast<uint8_t*>(pGameBase());
    for (CallSite& s : g_follow) {
        if (s.in) swapFive(base + s.rva, s.now, s.bytes);  // only if it's still ours
        s.in = false;
    }
    if (g_lensIn) swapFive(base + kLensStore, g_lensNow, kLensBytes);
    g_lensIn = g_chaseIn = false;
}

// The hooks, once a load. NULL when they are in, else why not (plain words, no quotes: it goes into a JSON string).
const char* hookChase() {
    if (g_chaseIn) return nullptr;
    if (g_chaseWhy) return g_chaseWhy;
    if (!pGameBase || !pMemRead || !(pGameVersion || pGameBuildName))
        return g_chaseWhy = "ViceHook is too old for the one camera";
    char said[128];
    if (!knownBuild(said, sizeof(said))) {
        log("the one camera is known in game build 1.0.2.1 only; ViceHook says this one is %s", said);
        return g_chaseWhy = "this game build isn't 1.0.2.1, the one the one camera is known in";
    }
    auto* base = static_cast<uint8_t*>(pGameBase());
    if (!base) return g_chaseWhy = "the game's third-person camera can't be read";
    for (const CallSite& s : g_follow) {
        uint8_t b[5];
        if (!pMemRead(base + s.rva, b, 5)) return g_chaseWhy = "the game's third-person camera can't be read";
        if (memcmp(b, s.bytes, 5) != 0) {
            const bool taken = b[0] == 0xE8 || b[0] == 0xE9;
            log("the one camera can't be used: %s (+0x%llX: %02X %02X %02X %02X %02X)",
                taken ? "another mod works the game's third-person camera already (FirstPersonRealism?)"
                      : "the third-person camera isn't where game build 1.0.2.1 has it",
                static_cast<unsigned long long>(s.rva), b[0], b[1], b[2], b[3], b[4]);
            return g_chaseWhy = taken ? "another mod already works the game's third-person camera"
                                      : "the game's third-person camera isn't where build 1.0.2.1 has it";
        }
    }
    for (const uintptr_t rva : {kFinalize, kViewState, kGuidToVehicle}) {
        uint8_t first = 0;
        if (!pMemRead(base + rva, &first, 1) || first == 0xCC || first == 0x00) {
            log("the one camera can't be used: no function at +0x%llX", static_cast<unsigned long long>(rva));
            return g_chaseWhy = "a function the one camera needs isn't where build 1.0.2.1 has it";
        }
    }
    uint64_t director = 0;
    if (!pMemRead(base + kDirector, &director, 8)) return g_chaseWhy = "the game's camera director can't be read";
    for (CallSite& s : g_follow) {
        uint8_t* const call = base + s.rva;
        uint8_t code[192];
        const size_t n = neckThunk(code, base + kFinalize, reinterpret_cast<const void*>(&onFollow));
        uint8_t* thunk = codeNear(call, code, n);  // kept for the life of the process, as the in-car view's
        memcpy(s.now, s.bytes, 5);
        const int32_t rel = thunk ? static_cast<int32_t>(thunk - (call + 5)) : 0;
        memcpy(s.now + 1, &rel, 4);
        if (!thunk || !swapFive(call, s.bytes, s.now)) {
            unhookChase();
            return g_chaseWhy = thunk ? "the game's code can't be changed" : "no memory near the game for the one camera";
        }
        s.in = true;
    }
    g_chaseIn = true;
    // the lens, if it is where it is known to be; without it the camera is placed all the same, with the game's own
    uint8_t* const store = base + kLensStore;
    uint8_t b[5] = {};
    if (pMemRead(store, b, 5) && memcmp(b, kLensBytes, 5) == 0) {
        uint8_t code[160];
        const size_t n = lensThunk(code, store + 5);
        if (uint8_t* thunk = codeNear(store, code, n)) {
            const int32_t rel = static_cast<int32_t>(thunk - (store + 5));
            g_lensNow[0] = 0xE9, memcpy(g_lensNow + 1, &rel, 4);
            g_lensIn = swapFive(store, kLensBytes, g_lensNow);
        }
    }
    if (!g_lensIn)
        log("the one camera keeps the game's own field of view: its place isn't as game build 1.0.2.1 has it "
            "(%02X %02X %02X %02X %02X)", b[0], b[1], b[2], b[3], b[4]);
    log("the one camera is ready (the game's third-person camera, %s%s)", said, g_lensIn ? ", with its lens" : "");
    return nullptr;
}

// ---- the camera keeps out of the world (roomfx.h): the script thread's half, the only thread that may ask for a ray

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

// Is it a plant? Which of the game's kinds of thing a ray meets is a number of bits, and nobody has measured in
// this game which bit is what; in the games before it, 256 was the plants. A chase camera should go through a bush,
// not come in for it. So for the log: every eighth time the map is met with every kind asked for, the same ray is
// cast once more without that bit. If those go on past what was met, the bit is the plants' here too, and the mod
// can leave it out (config.lua, cam_walls_tune's kinds) without the game being started again.
constexpr int kNoPlants = ~0x100;
struct Plants {  // (script thread)
    uint32_t met = 0, tried = 0, past = 0;
} g_plants;

// The game's own ray from A to B, through everything of IGNORE's (the player's vehicle); glass stops it. KINDS: which
// of the game's kinds of thing it meets (-1: all).
roomfx::Hit rayIn(roomfx::Vec a, roomfx::Vec b, Ent ignore, ULONGLONG now, int kinds) {
    const Vector3 from{a.x, a.y, a.z, 0}, to{b.x, b.y, b.z, 0};
    RayHit hit{};
    const int got = pRaycast(&from, &to, kinds, ignore, 4, &hit);
    if (got == 0) return {};
    if (got != 1) return {roomfx::FAILED, 0, 0};
    const roomfx::Vec at{hit.pos.x, hit.pos.y, hit.pos.z};
    const roomfx::Kind kind = kindOf(hit.entity, now);
    const float way = roomfx::length(at - a);
    if (kind == roomfx::MAP && kinds == -1 && ++g_plants.met % 8 == 0) {
        RayHit other{};
        const int again = pRaycast(&from, &to, kNoPlants, ignore, 4, &other);
        if (again >= 0) {
            g_plants.tried++;
            const roomfx::Vec there{other.pos.x, other.pos.y, other.pos.z};
            if (again == 0 || roomfx::length(there - a) > way + 0.3f) g_plants.past++;
        }
    }
    return {kind, way, hit.entity.a ^ (hit.entity.b * 0x9E3779B97F4A7C15ull)};
}

struct Roomer {  // (script thread)
    roomfx::Scout scout;
    roomfx::Tally all;   // since the last line in the log
    int64_t ticks = 0;   // the timer's, spent looking
    uint32_t had = 0;    // the camera's thread's last arm looked along
    ULONGLONG hadAt = 0, saidAt = 0;
    Peek atBody;
    uint8_t* body = nullptr;
} g_roomer;

// What it found, and what it cost: for the log, at most every 20 seconds while there is something to say, and as he
// gets out.
void roomSum(ULONGLONG now, bool over) {
    Roomer& r = g_roomer;
    if (!r.all.looks || (!over && now - r.saidAt < 20000)) return;
    r.saidAt = now;
    const uint32_t frames = g_roomFrames.exchange(0, std::memory_order_relaxed);
    const uint32_t in = g_roomIn.exchange(0, std::memory_order_relaxed);
    const float least = g_roomLeast.exchange(1.f, std::memory_order_relaxed);
    if (g_perfHz <= 0) {
        LARGE_INTEGER f;
        if (QueryPerformanceFrequency(&f)) g_perfHz = f.QuadPart;
    }
    const double us = g_perfHz > 0 ? double(r.ticks) * 1e6 / double(g_perfHz) / r.all.looks : 0.0;
    char failed[64] = "", plants[160] = "";
    if (r.all.failed) snprintf(failed, sizeof(failed), "; %u of its %u rays couldn't run", r.all.failed, r.all.rays);
    if (g_plants.tried)
        snprintf(plants, sizeof(plants), "; of %u rays that met the map and were cast again without the game's bit 256 "
                 "(the plants, in the games before), %u went on past it", g_plants.tried, g_plants.past);
    g_plants = Plants();
    log("the drift camera and the world: %u looks of %.1f rays and %.1f us each; in its way on these: the map %u, a "
        "vehicle %u, a thing %u, people %u (never come in for), and %u a post that was looked past; the way to where "
        "its end will be was looked along on %u, and was the shorter on %u; the camera was in on %u of %u frames, to "
        "%.0f%% of its arm at the least%s%s", r.all.looks, double(r.all.rays) / r.all.looks, us, r.all.map,
        r.all.vehicles, r.all.objects, r.all.people, r.all.posts, r.all.nexts, r.all.early, in, frames,
        double(least) * 100, failed, plants);
    r.all.clear(), r.ticks = 0;
}

void roomTick(Ent car, uint8_t* body, ULONGLONG now) {
    Roomer& r = g_roomer;
    if (body != r.body) r.body = body, r.atBody = Peek{}, r.scout.reset();
    while (g_rigLock.test_and_set(std::memory_order_acquire)) {}
    const roomfx::Rig g = g_rig;
    g_rigLock.clear(std::memory_order_release);
    if (g.count == r.had) {  // (the camera's thread placed no frame since: there is no arm to look along)
        if (r.hadAt && now - r.hadAt > 1000) r.scout.reset(), r.hadAt = 0;
        return roomSum(now, false);
    }
    r.had = g.count, r.hadAt = now;
    Pose p;
    if (!peek(r.atBody, body + 0x40, &p, sizeof(p)) || !sound(p)) return;
    const roomfx::Vec at{p.at.x + 32.f * float(p.at.sx), p.at.y + 32.f * float(p.at.sy), p.at.z};
    if (!r.scout.due(g, at, static_cast<uint32_t>(now))) return;
    const int64_t t0 = perfNow();
    const int kinds = g_chaseTune.kinds();
    const roomfx::Room found =
        r.scout.look(g, at, static_cast<uint32_t>(now), g_chaseTune.sizes(),
                     [car, now, kinds](roomfx::Vec a, roomfx::Vec b) { return rayIn(a, b, car, now, kinds); });
    r.ticks += perfNow() - t0;
    while (g_roomLock.test_and_set(std::memory_order_acquire)) {}
    g_room = found;
    g_roomLock.clear(std::memory_order_release);
    const roomfx::Tally& t = r.scout.tally();
    r.all.looks += t.looks, r.all.rays += t.rays, r.all.failed += t.failed, r.all.map += t.map;
    r.all.vehicles += t.vehicles, r.all.objects += t.objects, r.all.people += t.people, r.all.posts += t.posts;
    r.all.nexts += t.nexts, r.all.early += t.early;
    r.scout.counted();
    roomSum(now, false);
}

// He begins to use a vehicle: the game names it as he gets in, a moment before he is at its wheel and the drift camera
// (or an in-car view, or the air camera) comes in. Whatever the game's own camera does in that moment, a cut of its
// own is glided over like any change of view: it goes from the walker's camera to the vehicle's there. (His word,
// Dec 31, on the build before: "the foot to drift isnt smooth enought yet". The drift camera's own coming in is a
// change of view the frame stage is told of, chaseFrame; this is for the third of a second before it.)
constexpr unsigned kUsesMs = 1200;
void usesTick(Ent car) {
    static Ent used;
    if (car.valid() && car != used) viceGlideAllow(VICE_GLIDE_EVEN, kUsesMs);
    used = car;
}

// With a weapon out: does the game go on showing the camera placed here (it might have one of its own for aiming), and
// does what was written get to the frame it aims from? For the log, as the weapon goes away and every 15 seconds.
void aimTick(ULONGLONG now) {
    static struct { ULONGLONG since; uint32_t looks, others; uint64_t other; float off; Peek at, atCam, atFrame; } a;
    static const char* what = "";
    const ChaseView v = chaseView();
    const bool other = now - g_aimAt.load(std::memory_order_relaxed) < 500;
    const bool gun = other || (v.on && v.orbit >= orbitfx::GUN && now - g_chaseAt.load(std::memory_order_relaxed) < 500);
    if (a.since && (!gun || now - a.since > 15000)) {
        if (a.looks > 10)
            log("a weapon is out with %s up: on %u of %u looks the game showed another camera%s; its frame looked at most "
                "%.1f degrees from where that camera does", what, a.others, a.looks,
                a.others ? a.other ? " (its table is said below)" : " (none)" : "", double(a.off));
        if (a.looks > 10 && a.other)
            log("  that camera's table is at the game's +0x%llX", static_cast<unsigned long long>(
                a.other - reinterpret_cast<uint64_t>(pGameBase())));
        a = {};
    }
    if (!gun || !pGameBase || now - g_outAt.load(std::memory_order_relaxed) > 3000) return;
    if (!a.since) {
        constexpr const char* kViews[4] = {"the seat's view", "the hood's view", "the bumper's view", "the bow's view"};
        a.since = now;
        what = !other ? "the drift camera" : aimWord().air ? "the aircraft's camera" : kViews[g_optView.load(std::memory_order_relaxed) & 3];
    }
    uint64_t director = 0, active = 0, table = 0;
    memcpy(&director, static_cast<uint8_t*>(pGameBase()) + kDirector, 8);
    if (director < 0x10000 || !peek(a.at, reinterpret_cast<uint8_t*>(director) + kDirectorActive, &active, 8)) return;
    a.looks++;
    if (active != reinterpret_cast<uint64_t>(g_outCam.load(std::memory_order_relaxed))) {
        a.others++;
        if (active > 0x10000 && peek(a.atCam, reinterpret_cast<void*>(active), &table, 8)) a.other = table;
        return;
    }
    // (only against a look of this very moment: an old one would say how far he has turned since)
    if (now - g_outAt.load(std::memory_order_relaxed) > 50) return;
    Pose shown;
    if (!peek(a.atFrame, reinterpret_cast<uint8_t*>(director) + kDirectorFrame, &shown, sizeof(shown)) || !sound(shown)) return;
    const float yaw = g_outYaw.load(std::memory_order_relaxed), up = g_outUp.load(std::memory_order_relaxed);
    const neckfx::Vec f{std::cos(yaw) * std::cos(up), std::sin(yaw) * std::cos(up), std::sin(up)};
    a.off = std::max(a.off, std::acos(std::clamp(neckfx::dot(f, shown.forward.vec()), -1.f, 1.f)) * 57.29578f);
}

// On the script thread: a weapon is out in an aircraft, and which one that is.
void airAimTick(Ent car, bool driving, ULONGLONG now) {
    uint8_t* body = nullptr;
    // (for a while after the weapon is away the view is on its way back)
    if (driving && now - g_aimAt.load(std::memory_order_relaxed) < 6000 && aimWord().air && !hookChase())
        body = static_cast<uint8_t*>(reinterpret_cast<GuidToVehicleFn>(static_cast<uint8_t*>(pGameBase()) + kGuidToVehicle)(&car));
    if (body) g_carVouchedAt.store(now, std::memory_order_relaxed);
    g_airCar.store(body, std::memory_order_release);
}

// On the script thread: is it wanted, which car, and the mod is told twice a second how it goes.
void chaseTick(Ent car, bool driving, ULONGLONG now) {
    static ULONGLONG sentAt;
    static bool saidPlaced;
    if (!driving || now - g_chaseAt.load(std::memory_order_relaxed) >= 1000) {  // (nothing asked, or not for a second)
        // He got out with the drift camera up: it is let go on the next frame drawn, and the picture is the game's own
        // from there. That cut is glided over.
        if (!driving && g_chaseCar.load(std::memory_order_relaxed) && g_chaseWeight.load(std::memory_order_relaxed) > 0.05f &&
            now - g_chaseWroteAt.load(std::memory_order_relaxed) < 200)
            viceGlideAllow(VICE_GLIDE_EVEN, 400);
        g_chaseCar.store(nullptr, std::memory_order_release);
        sentAt = 0;
        roomSum(now, true);
        return;
    }
    const char* why = hookChase();
    uint8_t* body = nullptr;
    bool first = false;
    if (!why) {
        body = static_cast<uint8_t*>(reinterpret_cast<GuidToVehicleFn>(static_cast<uint8_t*>(pGameBase()) +
                                                                       kGuidToVehicle)(&car));
        int32_t mode = kThird;
        static Peek atMode;
        if (uint8_t* view = viewState())
            if (peek(atMode, view + kViewMode, &mode, 4) && mode == kFirstPerson) first = true, body = nullptr;
    }
    if (body) g_carVouchedAt.store(now, std::memory_order_relaxed);
    g_chaseCar.store(body, std::memory_order_release);
    if (body && pRaycast) roomTick(car, body, now);
    if (sentAt && now - sentAt < 500) return;
    sentAt = now;
    const uint32_t frames = g_chaseFrames.exchange(0, std::memory_order_relaxed);
    const uint32_t calls = g_chaseCalls.exchange(0, std::memory_order_relaxed);
    {
        static uint32_t said;
        static ULONGLONG saidAt;
        const uint32_t n = g_arrived.load(std::memory_order_relaxed);
        if (n != said && now - saidAt >= 3000) {
            log("the drift camera came in looking %.0f degrees round from where its rule has it, as the game's own view "
                "did, and swings round the car from there in %.2f s (%u times since this was last said)",
                double(g_arrivedRound.load(std::memory_order_relaxed)) * 57.29578,
                double(g_arrivedTook.load(std::memory_order_relaxed)), static_cast<unsigned>(n - said));
            said = n, saidAt = now;
        }
    }
    if (frames && !saidPlaced) {
        saidPlaced = true;
        log("the one camera places the view (%u of the game's last %u camera frames; the game's own field of view "
            "%.1f, the mod's %.1f; the view is %s)", frames, calls, g_gameLens.load(), g_chaseLens.load(),
            g_chaseRule.load() ? "worked out here on every frame" : "the mod's, carried on between its frames");
    }
    char json[250];
    if (why) snprintf(json, sizeof(json), "{\"ok\":false,\"why\":\"%s\"}", why);
    else snprintf(json, sizeof(json), "{\"ok\":true,\"frames\":%u,\"calls\":%u,\"first\":%s,\"lens\":%s,\"far\":%u,\"yaw\":%.3f,\"up\":%.3f}",
                  frames, calls, first ? "true" : "false", g_lensIn ? "true" : "false",
                  g_chaseFarOff.load(std::memory_order_relaxed), double(g_outYaw.load(std::memory_order_relaxed)),
                  double(g_outUp.load(std::memory_order_relaxed)));
    if (pEmit) pEmit("viceunleashed:chased", json);
}

// ---- events

int g_padKind;           // the pad used last, as last told the Lua mod: 1 Xbox, 2 PlayStation, 3 another, 0 none yet
bool g_gradient = true;  // has this ViceHook drawGradient and drawTextStyled? (VISE's stand-in may not, and Lua's
bool g_styled = true;    // vh.has can't tell)

void sayHello() {
    char json[420];
    snprintf(json, sizeof(json),
             "{\"version\":%d,\"build\":\"%s\",\"hooked\":%s,\"native\":true,\"inside\":true,\"gate\":true,"
             "\"back\":true,\"chase\":true,\"rule\":true,\"looks\":true,\"brief\":true,\"glides\":true,\"bow\":true,"
             "\"smooth\":true,\"orbit\":true,\"aim\":true,\"inertia\":true,\"velocity\":true,\"rider\":true,\"walls\":%s,\"pad\":%d,"
             "\"gradient\":%s,\"styled\":%s%s}",
             kProtocol, MG_VERSION_STR, g_hooked.load() ? "true" : "false", pRaycast ? "true" : "false", g_padKind,
             g_gradient ? "true" : "false", g_styled ? "true" : "false", g_family.load() ? ",\"family\":true" : "");
    if (pEmit) pEmit("viceunleashed:plugin", json);
}

double field(const char* json, const char* key, double fallback) {
    char k[32];
    snprintf(k, sizeof(k), "\"%s\":", key);
    const char* p = strstr(json, k);
    if (!p) return fallback;
    char* end = nullptr;
    const double v = strtod(p + strlen(k), &end);
    return end != p + strlen(k) ? v : fallback;
}

void onState(const char*, const char* json, void*) {
    if (!json) return;
    const double cap = field(json, "cap", 0), hide = field(json, "hide", 0);
    g_cap.store(cap > 0 && cap < 500 ? static_cast<float>(cap) : 0.f, std::memory_order_relaxed);
    g_hide.store(hide >= 0 && hide < 4294967296.0 ? static_cast<uint32_t>(hide) : 0u, std::memory_order_relaxed);
    const auto bits = [json](const char* name) {
        const double v = field(json, name, 0);
        return v >= 0 && v < 4294967296.0 ? static_cast<uint32_t>(v) : 0u;
    };
    g_waitWith.store(bits("with"), std::memory_order_relaxed);
    g_wait.store(bits("wait"), std::memory_order_relaxed);
    const double gear = field(json, "gear", 0);
    g_native.store(field(json, "native", 0) > 0, std::memory_order_relaxed);
    g_holdGear.store(gear >= 1 && gear <= 24 ? static_cast<int>(gear) : 0, std::memory_order_relaxed);
    g_stateAt.store(GetTickCount64(), std::memory_order_relaxed);
}
void onNeck(const char*, const char* json, void*) {
    if (!json) return;
    const bool in = field(json, "in", 0) > 0;
    g_neckWant.store(in, std::memory_order_relaxed);
    // (given back: which view it was and how it goes stays as said last, for the few frames until the game is out of it)
    if (!in) return g_neckAt.store(GetTickCount64(), std::memory_order_relaxed);
    g_neckLook.store(field(json, "look", 0) > 0, std::memory_order_relaxed);
    const auto option = [json](std::atomic<float>& o, const char* name, double usual, float low, float high) {
        o.store(std::clamp(static_cast<float>(field(json, name, usual)), low, high), std::memory_order_relaxed);
    };
    option(g_neckSlide, "slide", 0.5, 0.f, 1.f), option(g_neckTrack, "track", 0.7, 0.f, 1.f);
    option(g_neckSteer, "steer", 0, 0.f, 2.f), option(g_neckFar, "far", 20, 10.f, 40.f);
    option(g_optLean, "lean", 1, 0.f, 2.f), option(g_optTilt, "tilt", 1, 0.f, 2.f);
    option(g_optPush, "push", 1, 0.f, 2.f), option(g_optBumps, "bumps", 1, 0.f, 2.f);
    option(g_optUp, "up", 0, -1.f, 1.f), option(g_optFwd, "fwd", 0, -1.5f, 1.5f);
    option(g_optSlidePace, "sspeed", 1, 0.1f, 8.f), option(g_optSteerPace, "stspeed", 1, 0.1f, 8.f);
    option(g_optRoadPace, "tspeed", 1, 0.1f, 8.f), option(g_optSlideFrom, "from", 1, 0.f, 2.f);
    option(g_optBow, "bow", 2, -20.f, 30.f), option(g_optBowUp, "bowup", 0, -2.f, 2.f);
    // (a mod from before these two says neither: the smoothing as built, and no inertia, NeckFX's own movement)
    option(g_optSmooth, "smooth", 1, 0.f, 2.f), option(g_optInertia, "inertia", 0, 0.f, 2.f);
    // (nor the look into a slide of his Neck FX, nor its horizon lock)
    option(g_optVelocity, "velocity", -1, -1.f, 2.5f), option(g_optHorizon, "horizon", 0, 0.f, 1.f);
    for (size_t i = 0; i < kTunes; i++)
        g_tune[i].store(static_cast<float>(field(json, kTune[i].name, NAN)), std::memory_order_relaxed);
    g_tuneSaid.store(true, std::memory_order_relaxed);
    // (the rider's view on a bike: none unless the mod says "rider")
    for (size_t i = 0; i < kRides; i++)
        g_ride[i].store(static_cast<float>(field(json, kRide[i].name, i == 0 ? 0.0 : NAN)), std::memory_order_relaxed);
    // Another of the in-car views picked while one shows (the seat, the hood, the bumper, the bow): the camera is
    // somewhere else on the car from the next frame drawn. That cut is glided over.
    const int view = std::clamp(static_cast<int>(field(json, "view", 0)), 0, 3);
    if (view != g_optView.load(std::memory_order_relaxed) && g_viewOurs && !g_viewBackBy)
        viceGlideAllow(VICE_GLIDE_EVEN, 400);
    g_optView.store(view, std::memory_order_relaxed);
    g_neckAt.store(GetTickCount64(), std::memory_order_relaxed);
}
// How long a change of view takes, seconds ("s"); 0: a cut, as it was. The glide itself is ViceFlight.cpp's.
void onSmooth(const char*, const char* json, void*) {
    if (!json) return;
    viceGlideSet(static_cast<float>(field(json, "s", 0)));
    {
        // (and for the drift camera as it comes in: above lookHere)
        const double s = field(json, "s", 0);
        g_smoothS.store(std::isfinite(s) ? std::clamp(static_cast<float>(s), 0.f, 1.5f) : 0.f, std::memory_order_relaxed);
        viceGlideFlips(static_cast<float>(field(json, "behind", 0)), static_cast<float>(field(json, "ahead", 0)));
        const float base = static_cast<float>(field(json, "arrive", NAN)), turn = static_cast<float>(field(json, "aturn", NAN));
        const float times = static_cast<float>(field(json, "atimes", NAN)), show = static_cast<float>(field(json, "ashow", NAN));
        const float was = g_arriveSaid.exchange(base, std::memory_order_relaxed);
        const float wasTurn = g_arriveTurnSaid.exchange(turn, std::memory_order_relaxed);
        const float wasTimes = g_arriveTimesSaid.exchange(times, std::memory_order_relaxed);
        static float wasShow = NAN;
        const auto differs = [](float a, float b) { return std::isfinite(a) != std::isfinite(b) || (std::isfinite(a) && a != b); };
        viceChaseShow(!(show == 0));  // (the finished frame is put right after it came in, unless the mod says 0)
        if (differs(was, base) || differs(wasTurn, turn) || differs(wasTimes, times) || differs(wasShow, show)) {
            wasShow = show;
            if (!std::isfinite(base) && !std::isfinite(turn) && !std::isfinite(times) && !std::isfinite(show))
                log("the drift camera as it comes in: its numbers are as built again");
            else log("the drift camera as it comes in, as the mod says now: it swings round from the picture's view in %.2f s, "
                     "and %.2f s more for half a turn (at the %.2f s a change of view takes); getting in, the change is "
                     "glided over in %.1f times the usual length; the finished frame is %s",
                     double(arriveTime(0, glidefx::kSeconds)), double(arriveTime(3.14159265f, glidefx::kSeconds) -
                     arriveTime(0, glidefx::kSeconds)), double(glidefx::kSeconds),
                     double(std::isfinite(times) ? std::clamp(times, 0.5f, 4.f) : kArriveTimes),
                     show == 0 ? "left as the game makes it" : "put right where the game shows something else");
        }
    }
    // Numbers for the camera at walls, when the mod says any (for tuning while the game runs: roomfx.h, Tune): the
    // drift camera's, the air camera's ("a..."), and what the two share.
    const auto said = [json](const char* name) { return static_cast<float>(field(json, name, NAN)); };
    roomfx::Said chase, air;
    chase.skin = said("skin"), chase.clear = said("clear"), chase.thin = said("thin"), chase.lead = said("lead");
    air.skin = said("askin"), air.thin = said("athin"), air.lead = said("alead");
    chase.in = air.in = said("tin"), chase.out = air.out = said("tout"), chase.hold = air.hold = said("thold");
    chase.kinds = air.kinds = field(json, "kinds", 0);
    if (g_chaseTune.set(chase)) {
        const roomfx::Sizes s = g_chaseTune.sizes();
        const roomfx::Pace p = g_chaseTune.pace();
        if (g_chaseTune.plain())
            log("the drift camera at walls: its numbers are as built again");
        else
            log("the drift camera at walls, as the mod says now: %.2f m off one in its way, %.2f m off one beside it, a "
                "post is up to %.2f m to each side, looking %.2f s ahead; in over %.3f s, a wait of %.2f s, out over "
                "%.2f s; the rays' kinds 0x%08X", double(s.skin), double(s.clear), double(s.thin), double(s.lead),
                double(p.in), double(p.hold), double(p.out), static_cast<unsigned>(g_chaseTune.kinds()));
    }
    viceRoomSet(field(json, "walls", 0) > 0, air);  // (the air camera's: the drift camera's own comes with its word)
}
// The numbers of the player's own look, as the mod says them (orbitfx::Tune has them as built)
struct OrbitWord { const char* name; float orbitfx::Tune::* at; float low, high; };
constexpr OrbitWord kOrbitWords[] = {
    {"oyaw", &orbitfx::Tune::yaw, 10, 500},         {"opitch", &orbitfx::Tune::pitch, 0, 300},
    {"ocurve", &orbitfx::Tune::curve, 1, 4},        {"ogunyaw", &orbitfx::Tune::gunYaw, 5, 400},
    {"ogunpitch", &orbitfx::Tune::gunPitch, 0, 300}, {"oguncurve", &orbitfx::Tune::gunCurve, 1, 4},
    {"oboost", &orbitfx::Tune::boost, 0, 300},      {"oboostin", &orbitfx::Tune::boostIn, 0, 3},
    {"odead", &orbitfx::Tune::dead, 0, 0.6f},       {"oup", &orbitfx::Tune::up, 0, 1},
    {"odown", &orbitfx::Tune::down, 0, 1},          {"owait", &orbitfx::Tune::wait, 0, 600},
    {"ogunwait", &orbitfx::Tune::gunWait, 0, 600},  {"oback", &orbitfx::Tune::back, 0.2f, 5},
    {"olift", &orbitfx::Tune::lift, 0, 4},          {"olevel", &orbitfx::Tune::level, -30, 20},
    {"ozoom", &orbitfx::Tune::zoom, 0.4f, 1}};
void onAim(const char*, const char* json, void*) {
    if (!json) return;
    const auto number = [json](const char* name, double usual, float low, float high) {
        const double v = field(json, name, usual);
        return std::isfinite(v) ? std::clamp(static_cast<float>(v), low, high) : static_cast<float>(usual);
    };
    AimWord w;
    w.mode = static_cast<orbitfx::Mode>(static_cast<int>(number("orb", 0, 0.f, 3.f)));
    w.sx = number("sx", 0, -1.f, 1.f), w.sy = number("sy", 0, -1.f, 1.f);
    w.top = number("top", 0, 0.f, 25.f), w.high = number("high", -1, -1.f, 5000.f), w.air = field(json, "air", 0) > 0;
    for (const OrbitWord& o : kOrbitWords) w.orb.*o.at = number(o.name, static_cast<double>(w.orb.*o.at), o.low, o.high);
    if (pGameBase) memcpy(&w.ms, static_cast<uint8_t*>(pGameBase()) + kGameMs, 4);
    while (g_aimLock.test_and_set(std::memory_order_acquire)) {}
    g_aimWord = w;
    g_aimLock.clear(std::memory_order_release);
    if (w.mode >= orbitfx::GUN) g_aimAt.store(GetTickCount64(), std::memory_order_relaxed);
}
void onChase(const char*, const char* json, void*) {
    if (!json) return;
    const auto number = [json](const char* name, double usual, float low, float high) {
        const double v = field(json, name, usual);
        return std::isfinite(v) ? std::clamp(static_cast<float>(v), low, high) : static_cast<float>(usual);
    };
    // A word with "part" (the mod sends those between, while none of the settings has changed) has only what moves: the
    // rest is as the last whole one had it. With none to go by it is left alone: a whole one comes twice a second.
    static ChaseView whole;  // (script thread only, as every subscriber)
    // (A yaw that is no number is the camera off for that word, part or whole, as it always was: below.)
    const bool part = field(json, "part", 0) > 0;
    if (part && !whole.on) return;
    const double yaw = field(json, "yaw", NAN);
    const bool sound = std::isfinite(yaw) && std::fabs(yaw) < 1000;
    if (part && sound) {
        ChaseView v = whole;
        v.yaw = static_cast<float>(yaw), v.rate = number("rate", 0, -20.f, 20.f);
        v.gx = number("gx", 0, -kChaseGrade, kChaseGrade), v.gy = number("gy", 0, -kChaseGrade, kChaseGrade);
        v.look = number("look", 0, -3.2f, 3.2f);
        v.tvx = number("tvx", 0, -200.f, 200.f), v.tvy = number("tvy", 0, -200.f, 200.f);
        v.anew = static_cast<int>(number("anew", 0, 0.f, 1e6f));
        v.sx = number("sx", 0, -1.f, 1.f), v.sy = number("sy", 0, -1.f, 1.f);
        v.orbit = static_cast<orbitfx::Mode>(static_cast<int>(number("orb", 0, 0.f, 3.f)));
        if (pGameBase) memcpy(&v.ms, static_cast<uint8_t*>(pGameBase()) + kGameMs, 4);
        while (g_chaseLock.test_and_set(std::memory_order_acquire)) {}
        g_chaseView = v;
        g_chaseLock.clear(std::memory_order_release);
        g_chaseAt.store(GetTickCount64(), std::memory_order_relaxed);
        return;
    }
    ChaseView v;
    v.on = field(json, "on", 0) > 0 && sound;
    v.yaw = v.on ? static_cast<float>(yaw) : 0.f;
    v.rate = number("rate", 0, -20.f, 20.f);
    v.dist = number("dist", 5.5, 1.f, 30.f), v.height = number("height", 1.6, -2.f, 15.f);
    v.aim = number("aim", 0.7, -2.f, 5.f);
    v.gx = number("gx", 0, -kChaseGrade, kChaseGrade), v.gy = number("gy", 0, -kChaseGrade, kChaseGrade);
    v.lens = number("fov", 0, 0.f, 120.f);
    v.heave = number("heave", 0, 0.f, 8.f);
    v.walls = field(json, "walls", 0) > 0, v.top = number("top", 0, 0.f, 25.f);
    v.half = number("half", 1, 0.f, 15.f);
    // the rule worked out here: its numbers as main.lua has them (each held to what makes sense)
    v.rule = field(json, "rule", 0) > 0;
    const chasefx::Settings built;
    v.set.swing = number("swing", built.swing, 0.f, 1.5f), v.set.lag = number("lag", built.lag, 0.5f, 40.f);
    v.set.easeAim = number("ease", built.easeAim, 0.5f, 60.f), v.set.dead = number("dead", built.dead, 0.f, 1.f);
    v.set.deadIn = number("din", built.deadIn, 0.05f, 5.f), v.set.deadStill = number("still", built.deadStill, 0.f, 5.f);
    v.set.deadQuiet = number("quiet", built.deadQuiet, 0.f, 1.f), v.set.deadTurn = number("turn", built.deadTurn, 0.f, 6.f);
    v.set.deadSlide = number("dslide", built.deadSlide, 0.f, 3.2f);
    v.set.deadStraight = number("straight", built.deadStraight, 0.f, 1.f);
    v.set.deadOff = number("doff", built.deadOff, 0.f, 1.f);
    v.set.farthest = number("far", built.farthest, 0.5f, 3.1416f);
    v.look = number("look", 0, -3.2f, 3.2f), v.looks = number("looks", 0, 0.f, 3.f), v.soft = field(json, "soft", 0) > 0;
    v.glide = number("glide", 0, 0.f, 3.f);
    v.tvx = number("tvx", 0, -200.f, 200.f), v.tvy = number("tvy", 0, -200.f, 200.f);
    v.anew = static_cast<int>(number("anew", 0, 0.f, 1e6f));
    // the player's own look: the stick, what he may do with it, and its numbers (kOrbitWords)
    v.sx = number("sx", 0, -1.f, 1.f), v.sy = number("sy", 0, -1.f, 1.f);
    v.orbit = static_cast<orbitfx::Mode>(static_cast<int>(number("orb", 0, 0.f, 3.f)));
    for (const OrbitWord& w : kOrbitWords) v.orb.*w.at = number(w.name, static_cast<double>(v.orb.*w.at), w.low, w.high);
    if (!part) whole = v, whole.on = field(json, "on", 0) > 0;
    if (pGameBase) memcpy(&v.ms, static_cast<uint8_t*>(pGameBase()) + kGameMs, 4);
    while (g_chaseLock.test_and_set(std::memory_order_acquire)) {}
    if (!v.on) {  // (off: the view it had is kept for the way out)
        const ChaseView was = g_chaseView;
        v.yaw = was.yaw, v.rate = 0, v.dist = was.dist, v.height = was.height, v.aim = was.aim;
        v.gx = was.gx, v.gy = was.gy, v.lens = was.lens;
        v.rule = was.rule, v.set = was.set, v.look = was.look, v.looks = was.looks, v.soft = was.soft, v.glide = was.glide;
        v.tvx = was.tvx, v.tvy = was.tvy, v.anew = was.anew;
        v.orb = was.orb, v.top = was.top, v.half = was.half;
    }
    g_chaseView = v;
    g_chaseLock.clear(std::memory_order_release);
    g_chaseAt.store(GetTickCount64(), std::memory_order_relaxed);
}
// The developer's meter (dev.lua, not in the release) asks once a second; while it does, the plugin says once a second
// what its own work took: the one camera's frame, the script thread's tick, ViceHook's guarded reads and the quick
// page questions (microseconds: the average, the most, how many). Nothing is said to a mod that doesn't ask.
std::atomic<ULONGLONG> g_meterAt{0};
void onMeter(const char*, const char*, void*) { g_meterAt.store(GetTickCount64(), std::memory_order_relaxed); }
void spentTick(ULONGLONG now) {
    static ULONGLONG sentAt;
    if (now - g_meterAt.load(std::memory_order_relaxed) >= 3000 || now - sentAt < 1000) return;
    double c, cm, t, tm, g, gm, q, qm;
    uint32_t cn, tn, gn, qn;
    g_spentCamera.take(&c, &cm, &cn), g_spentScript.take(&t, &tm, &tn), g_spentGuard.take(&g, &gm, &gn);
    g_spentQuick.take(&q, &qm, &qn);
    const uint32_t lens = g_lensCalls.exchange(0, std::memory_order_relaxed);
    const bool first = now - sentAt > 5000;  // (what gathered while nobody asked isn't of this second)
    sentAt = now;
    if (first || !pEmit) return;
    char json[400];
    snprintf(json, sizeof(json), "{\"cam\":%.2f,\"camMost\":%.1f,\"camN\":%u,\"tick\":%.2f,\"tickMost\":%.1f,"
             "\"tickN\":%u,\"guard\":%.1f,\"guardMost\":%.1f,\"guardN\":%u,\"quick\":%.2f,\"quickMost\":%.1f,"
             "\"quickN\":%u,\"lensN\":%u}", c, cm, cn, t, tm, tn, g, gm, gn, q, qm, qn, lens);
    pEmit("viceunleashed:spent", json);
}
void onShown(const char*, const char* json, void*) {
    if (!json) return;
    g_shown.store(field(json, "on", 0) > 0, std::memory_order_relaxed);
    g_shownAt.store(GetTickCount64(), std::memory_order_relaxed);
}
void onHello(const char*, const char*, void*) { sayHello(); }

// ---- the script: the speed cap on the player's car

Ent g_capped;  // the car this plugin capped (script thread)

void dropCap() {
    if (g_capped.valid() && exists(g_capped)) pHandlingReset(g_capped);
    g_capped = Ent{};
}

// Runs on the script thread just before a plugin reload unloads this module.
void onUnload() {
    dropCap();
    unhook();
    // the gearbox: left alone from here on, the hook out, and a moment for a physics thread still in the detour to
    // leave it before this module goes (ViceHook takes the hook out too, just before that)
    g_gearbox.store(nullptr, std::memory_order_release);
    const bool wait = g_hookId || g_neckIn || g_chaseIn;
    if (g_hookId && pHookRemove) pHookRemove(g_hookId);
    g_hookId = 0;
    // the in-car view: the same, and third person asked for (there is no next tick to put "no request" back in)
    if (g_viewOurs)
        if (uint8_t* view = viewState()) requestView(view, kThird);
    g_viewOurs = false, g_viewBackBy = 0;
    unhookNeck();
    unhookChase();
    if (wait) Sleep(30);
}

void scriptMain() {
    if (pSubscribe) {
        pSubscribe(g_module, "viceunleashed:state", onState, nullptr);
        pSubscribe(g_module, "viceunleashed:hello", onHello, nullptr);
        pSubscribe(g_module, "viceunleashed:neck", onNeck, nullptr);
        pSubscribe(g_module, "viceunleashed:shown", onShown, nullptr);
        pSubscribe(g_module, "viceunleashed:chase", onChase, nullptr);
        pSubscribe(g_module, "viceunleashed:aim", onAim, nullptr);
        pSubscribe(g_module, "viceunleashed:meter", onMeter, nullptr);
        pSubscribe(g_module, "viceunleashed:smooth", onSmooth, nullptr);
    }
    if (pUnloadHandlerRegister) pUnloadHandlerRegister(g_module, onUnload);
    const uint32_t hv = pHookVersion ? pHookVersion() : 0;
    log("%s loaded, under ViceHook %u.%u.%u", MG_VERSION_STR, (hv >> 16) & 0xFF, (hv >> 8) & 0xFF, hv & 0xFF);
    if (pPages) log("what the one camera reads on every frame is asked of Windows the quick way (the pages alone)");
    else log("Windows' quick question about pages isn't there: what the one camera reads on every frame is asked of "
             "ViceHook, and that stands for %u ms", static_cast<unsigned>(kPeekMs));
    sayHello();
    Ent refused{};      // a car whose cap couldn't be set
    float applied = 0;  // the cap on g_capped
    ULONGLONG nextLook = 0;
    ULONGLONG nextPad = 0;
    int waits = 0;
    bool gaveUp = false;
    for (;;) {
        const ULONGLONG now = GetTickCount64();
        const int64_t began = perfNow();
        if (pPadKind && now >= nextPad) {
            nextPad = now + 1000;
            const int kind = pPadKind();
            if (kind != g_padKind) g_padKind = kind, sayHello();
        }
        if (now >= nextLook) {
            nextLook = now + (g_hooked.load() ? 2000 : 500);
            if (g_hooked.load() && !stillHooked()) {
                g_hooked.store(false);  // ViceHook moved its hook: ours went with it
                gaveUp = false, waits = 0;
                log("SDL_GetGamepadButton was hooked again by ViceHook: looking again");
            }
            if (!g_hooked.load() && !gaveUp) {
                const HookResult r = tryHook();
                if (r == HOOK_DONE) {
                    sayHello();
                } else if (r == HOOK_NO || ++waits > 240) {  // 2 minutes
                    gaveUp = true;
                    if (r != HOOK_NO)
                        log("SDL_GetGamepadButton never got ViceHook's hook: the shift buttons can't be kept from "
                            "the game (this runner may not read pads through SDL 3)");
                    sayHello();
                }
            }
        }

        if (g_hooked.load()) reportReads(now), gateTick();
        const Ent me = playerPed();
        const Ent car = me.valid() ? vehicleOf(me) : Ent{};
        const bool driving = car.valid() && driverOf(car) == me;
        const bool fresh = now - g_stateAt.load(std::memory_order_relaxed) < 1000;
        // (the glide between views looks at the frames while he drives, and a moment on: from the moment he uses a
        // vehicle, before he is at its wheel, so that the picture's going is known as the drift camera comes in)
        if (car.valid()) viceGlideLive(2000);
        {
            static bool drove;
            if (driving && !drove) g_satAt.store(now, std::memory_order_relaxed);
            drove = driving;
        }
        usesTick(car);
        nativeTick(car, driving, now);
        neckTick(car, driving, now);
        chaseTick(car, driving, now);
        airAimTick(car, driving, now);
        aimTick(now);
        const float want = driving && fresh ? g_cap.load(std::memory_order_relaxed) : 0.f;
        if (g_capped.valid() && (g_capped != car || want <= 0)) dropCap(), applied = 0;
        if (car != refused) refused = Ent{};
        if (want > 0 && car != refused && (car != g_capped || want != applied)) {
            if (pHandlingSet(car, kSpeedCap, want)) {
                g_capped = car, applied = want;
            } else {
                refused = car;  // ViceHook.log says why; not again for this car
                log("this car's speed cap can't be set: the limiter can't hold it");
                if (pEmit) pEmit("viceunleashed:cap_refused", "{}");
            }
        }
        g_spentScript.add(perfNow() - began);
        spentTick(now);
        pWait(0);
    }
}

bool resolve() {
    HMODULE vh = GetModuleHandleW(L"ViceHook.dll");
    if (!vh) return false;
    auto get = [&](const char* n) { return reinterpret_cast<void*>(GetProcAddress(vh, n)); };
    pLog = reinterpret_cast<LogLineFn>(get("logLine"));
    pScriptRegister = reinterpret_cast<ScriptRegisterFn>(get("scriptRegister"));
    pScriptUnregister = reinterpret_cast<ScriptUnregisterFn>(get("scriptUnregister"));
    pWait = reinterpret_cast<ScriptWaitFn>(get("scriptWait"));
    pInit = reinterpret_cast<NativeInitFn>(get("nativeInit"));
    pPush = reinterpret_cast<NativePushFn>(get("nativePush64"));
    pCall = reinterpret_cast<NativeCallFn>(get("nativeCall"));
    pHandlingSet = reinterpret_cast<HandlingSetFn>(get("vehicleHandlingSet"));
    pHandlingReset = reinterpret_cast<HandlingResetFn>(get("vehicleHandlingReset"));
    pSubscribe = reinterpret_cast<EventSubscribeFn>(get("eventSubscribe"));
    pEmit = reinterpret_cast<EventEmitFn>(get("eventEmit"));
    pUnloadHandlerRegister = reinterpret_cast<UnloadHandlerRegisterFn>(get("unloadHandlerRegister"));
    pHookVersion = reinterpret_cast<HookVersionFn>(get("getHookVersion"));
    pPadKind = reinterpret_cast<PadKindFn>(get("getPadKind"));
    g_gradient = get("drawGradient") != nullptr;
    g_styled = get("drawTextStyled") != nullptr;
    pGameBase = reinterpret_cast<GameBaseFn>(get("getGameBase"));
    pMemRead = reinterpret_cast<MemReadFn>(get("memRead"));
    if (HMODULE k32 = GetModuleHandleW(L"kernel32.dll"))
        pPages = reinterpret_cast<PagesFn>(reinterpret_cast<void*>(GetProcAddress(k32, "K32QueryWorkingSetEx")));
    pMemWrite = reinterpret_cast<MemWriteFn>(get("memWrite"));
    pHookInstall = reinterpret_cast<HookInstallFn>(get("hookInstall"));
    pHookRemove = reinterpret_cast<HookRemoveFn>(get("hookRemove"));
    pGameVersion = reinterpret_cast<GameVersionFn>(get("getGameVersion"));
    pGameBuildName = reinterpret_cast<GameBuildNameFn>(get("getGameBuildName"));
    pRaycast = reinterpret_cast<RaycastFn>(get("raycast"));
    if (!pScriptRegister || !pWait || !pInit || !pPush || !pCall || !pHandlingSet || !pHandlingReset || !pSubscribe ||
        !pEmit) {
        log("this ViceHook.dll lacks what the plugin needs (0.24.0 or newer): not started");
        return false;
    }
    return true;
}

}  // namespace

BOOL APIENTRY DllMain(HMODULE module, DWORD reason, LPVOID closing) {
    if (reason == DLL_PROCESS_ATTACH) {
        g_module = module;
        DisableThreadLibraryCalls(module);
        if (resolve()) pScriptRegister(module, scriptMain);
        viceFlightAttach(module);  // the air camera: a script of its own, and one place in the game's code
        viceSteerAttach(module);   // the steering wheel and the hands: a script, and two places
    } else if (reason == DLL_PROCESS_DETACH) {
        if (!closing) viceSteerDetach();
        if (!closing) viceFlightDetach();       // (as the game closes its other threads are gone, and nothing is drawn)
        unhook(), unhookNeck(), unhookChase();  // in case the unload handler didn't run (an older ViceHook)
        if (pScriptUnregister) pScriptUnregister(module);
    }
    return TRUE;
}
