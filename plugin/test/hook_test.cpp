// Tests ViceUnleashed.cpp's SDL_GetGamepadButton hook on Linux, on real machine code: a stand-in for SDL's function is
// a 5-byte jump (E9 rel32) to a stand-in for ViceHook's detour, as MinHook leaves it, and the test calls through it.
// And its hook on the game's gearbox update: a stand-in game image with the three functions at the places they have
// in game build 1.0.2.1, a stand-in gearbox, and stand-ins for ViceHook's hookInstall, memRead and the build's name.
// And the in-car view: the same image with the call that finishes the game's first-person camera at its place, made
// for real through the plugin's thunk, a car driven past it frame by frame, and a stand-in for the game's view.
//   g++ -std=c++17 -I plugin/test plugin/test/hook_test.cpp -o build/hook_test && build/hook_test
#include <string>
#include <vector>
#include <cstddef>
#include <cstdio>
#include <cwchar>
#include "../ViceUnleashed.cpp"

// (the air camera has tests of its own: plugin/flight/test)
bool viceFlightAttach(HMODULE) { return true; }
void viceFlightDetach() {}
// (the steering wheel too: plugin/steer/test)
bool viceSteerAttach(HMODULE) { return true; }
void viceSteerDetach() {}
// (and so has the glide between views, which is in the same file: here it is noted what this file's scripts say to it,
// and the test says what it answers)
struct GlideSaid {
    float seconds = -1;
    int lives = 0, allows = 0, shape = 0, leads = 0, askeds = 0, offs = 0;
    unsigned ms = 0;
    void* vehicle = nullptr;
    bool lead = false, asks = false;  // the answers: there is a way in; the game may be asked
} g_glide;
void viceGlideSet(float seconds) { g_glide.seconds = seconds; }
static int g_airWallsSaid = -1;
static roomfx::Said g_airSaid;
void viceRoomSet(bool on, const roomfx::Said& said) { g_airWallsSaid = on, g_airSaid = said; }
void viceGlideLive(unsigned) { g_glide.lives++; }
void viceGlideAllow(int shape, unsigned ms) { g_glide.allows++, g_glide.shape = shape, g_glide.ms = ms; }
static struct { int n = 0; bool down = false, kept = false, inside = false; float behind = 0, ahead = 0; } g_r3Said;
void viceGlideR3(bool down, bool kept, bool inside) { g_r3Said.n++, g_r3Said.down = down, g_r3Said.kept = kept, g_r3Said.inside = inside; }
void viceGlideFlips(float behind, float ahead) { g_r3Said.behind = behind, g_r3Said.ahead = ahead; }
bool viceGlideLead(void* vehicle) { return g_glide.leads++, g_glide.vehicle = vehicle, g_glide.lead; }
bool viceGlideAsks(unsigned long long) { return g_glide.asks; }
void viceGlideAsked(unsigned) { g_glide.askeds++; }
void viceGlideLeadOff() { g_glide.offs++; }
// (the drift camera's way in: what it says of each frame it places, and what it is told of the finished frames)
struct ChaseSaid {
    ViceChaseFrame last{};
    int frames = 0, arrivals = 0, watches = 0;
    unsigned seen = 0;  // the answer: ms the finished frames have been looked at
    int show = -1;
} g_chaseSaid;
void viceChaseFrame(const ViceChaseFrame& f) {
    g_chaseSaid.last = f, g_chaseSaid.frames++;
    if (f.arrives) g_chaseSaid.arrivals++;
    if (f.watch) g_chaseSaid.watches++;
}
unsigned viceGlideSeen() { return g_chaseSaid.seen; }
void viceChaseShow(bool on) { g_chaseSaid.show = on; }

HMODULE g_testSdl;
void* g_testButtonFn;
const wchar_t* g_testPlugin;
const void* g_testCode;
const wchar_t* g_testCodeName = L"";
ULONGLONG g_testNow = 1000000;

static int g_viceHookCalls;
static uint32_t g_padUp;  // buttons that read up (bits); the rest read pressed
static bool viceHookDetour(void*, int button) {  // ViceHook's detour: every button reads pressed, but those
    g_viceHookCalls++;
    return button >= 0 && !(button < 32 && (g_padUp >> button & 1));
}
static bool otherDetour(void*, int) { return true; }

static int g_failed;
#define CHECK(c, what)                                                    \
    do {                                                                  \
        if (c) printf("pass %s\n", what);                                 \
        else printf("FAIL %s (line %d)\n", what, __LINE__), g_failed++;  \
    } while (0)
static const char* words(const char* format, double a = 0, double b = 0) {  // for a CHECK's text with numbers in it
    static char text[400];
    return snprintf(text, sizeof(text), format, a, b), text;
}

// An executable page within 2 GB of the test's code, holding SDL's stand-in at an 8-byte aligned address.
static uint8_t* sdlNear(void* code) {
    const uintptr_t base = reinterpret_cast<uintptr_t>(code) & ~uintptr_t(0xFFFF);
    for (uintptr_t i = 64; i < 0x7000; i++) {
        void* p = VirtualAlloc(reinterpret_cast<void*>(base + i * 0x10000), 4096, MEM_RESERVE | MEM_COMMIT,
                               PAGE_EXECUTE_READWRITE);
        if (p) return static_cast<uint8_t*>(p);
    }
    return nullptr;
}

static void jumpTo(uint8_t* at, void* to) {  // E9 rel32, then the rest of a function's first 8 bytes
    const int32_t rel = static_cast<int32_t>(reinterpret_cast<uint8_t*>(to) - (at + 5));
    at[0] = 0xE9;
    memcpy(at + 1, &rel, 4);
    at[5] = 0xCC, at[6] = 0xCC, at[7] = 0xCC;
}

static void state(const char* json) { onState("viceunleashed:state", json, nullptr); }

// ---- the game's own gearbox

static uint8_t* g_image;          // the stand-in game image
constexpr size_t kImageSize = 0x0B06D000;
static uint8_t g_vehicle[0x100];  // a CVehicle: its ECS handle at +0x9C
static uint8_t g_c10[0x200];      // its handling component: the gearbox at +0x10
static uint8_t* const g_gb = g_c10 + 0x10;
static uint8_t g_other[0x200];    // a traffic car's gearbox
static float g_ratios[8];
static int g_updates, g_lowSeen, g_highSeen, g_wants = 6;
static bool g_updateCaps;  // the game's update sets a limit of its own during the call

static void* guidToVehicle(const Ent* e) { return e->a == 77 ? g_vehicle : nullptr; }
static void* vehicleToC10(uint32_t ecs) { return ecs == 0x51 ? g_c10 : nullptr; }
// the game's update: it wants a gear (g_wants) and takes the nearest one inside the limits
static float gameUpdate(void* gb, float, float, float, float, uint8_t a6, float a7, float, float, float, float,
                        float, float, float a14) {
    auto* p = static_cast<uint8_t*>(gb);
    g_updates++;
    g_lowSeen = i32(p, kLowest), g_highSeen = i32(p, kHighest);
    const int32_t want = g_wants > g_highSeen ? g_highSeen : (g_wants < g_lowSeen ? g_lowSeen : g_wants);
    setI32(p, kEngaged, want);
    if (g_updateCaps) setI32(p, kHighest, 4);
    return a6 + a7 + a14;
}
static void absJump(uint8_t* at, void* to) {  // mov rax, to; jmp rax
    at[0] = 0x48, at[1] = 0xB8;
    memcpy(at + 2, &to, 8);
    at[10] = 0xFF, at[11] = 0xE0;
}
static int g_installs, g_removes;
static bool g_refuse, g_noOriginal;
static int fakeHookInstall(HMODULE, void* target, void*, void** original, const void* expected, int n) {
    if (g_refuse || memcmp(target, expected, n) != 0) return 0;
    if (!g_noOriginal) *original = reinterpret_cast<void*>(&gameUpdate);
    g_installs++;
    return 5;
}
static BOOL fakeHookRemove(int id) { return g_removes += id == 5, TRUE; }
static int g_asks;         // ViceHook's guarded reads so far
static bool g_refuseRead;  // the memory asked about isn't there
static BOOL fakeMemRead(const void* at, void* out, size_t n) {
    g_asks++;
    if (!at || g_refuseRead) return FALSE;
    memcpy(out, at, n);
    return TRUE;
}
// Windows' quick question about pages (K32QueryWorkingSetEx), as the test has it answer
enum Quick { QUICK_YES, QUICK_LARGE, QUICK_AWAY, QUICK_NOACCESS, QUICK_GUARD, QUICK_BAD, QUICK_FAILS };
static Quick g_quick;
static int g_quickCalls, g_quickPages, g_quickBad = -1;  // calls so far; pages in the last; which page of it isn't there
static BOOL fakePages(HANDLE, PVOID info, DWORD bytes) {
    auto* ws = static_cast<PSAPI_WORKING_SET_EX_INFORMATION*>(info);
    const DWORD count = bytes / sizeof(*ws);
    g_quickCalls++, g_quickPages = static_cast<int>(count);
    if (g_quick == QUICK_FAILS) return FALSE;
    for (DWORD i = 0; i < count; i++) {
        if (reinterpret_cast<uintptr_t>(ws[i].VirtualAddress) & 4095) g_quickPages = -1;  // (not asked by the page)
        auto& v = ws[i].VirtualAttributes;
        v.Valid = g_quick != QUICK_AWAY && static_cast<int>(i) != g_quickBad;
        v.LargePage = g_quick == QUICK_LARGE, v.Bad = g_quick == QUICK_BAD;
        v.Win32Protection = g_quick == QUICK_NOACCESS ? PAGE_NOACCESS
                            : g_quick == QUICK_GUARD ? PAGE_READWRITE | PAGE_GUARD : PAGE_READWRITE;
    }
    return TRUE;
}
static int g_writes;
static BOOL fakeMemWrite(void* at, const void* from, size_t n) {
    g_writes++;
    memcpy(at, from, n);
    return TRUE;
}
static void* fakeGameBase() { return g_image; }
static uint32_t g_stamp = 1794606036u;
static const char* g_buildName = "Xbox Series 1.0.2.1";
static uint32_t fakeGameVersion() { return g_stamp; }
static int fakeBuildName(char* out, int cap) {
    snprintf(out, cap, "%s", g_buildName);
    return static_cast<int>(strlen(g_buildName));
}
static char g_json[256], g_viewJson[256], g_chasedJson[256], g_helloJson[384], g_spentJson[400], g_logged[4096];
static int g_viewSaid, g_chasedSaid, g_spentSaid;
static BOOL fakeEmit(const char* name, const char* json) {
    if (strcmp(name, "viceunleashed:gearbox") == 0) snprintf(g_json, sizeof(g_json), "%s", json);
    if (strcmp(name, "viceunleashed:view") == 0) snprintf(g_viewJson, sizeof(g_viewJson), "%s", json), g_viewSaid++;
    if (strcmp(name, "viceunleashed:chased") == 0) snprintf(g_chasedJson, sizeof(g_chasedJson), "%s", json), g_chasedSaid++;
    if (strcmp(name, "viceunleashed:plugin") == 0) snprintf(g_helloJson, sizeof(g_helloJson), "%s", json);
    if (strcmp(name, "viceunleashed:spent") == 0) snprintf(g_spentJson, sizeof(g_spentJson), "%s", json), g_spentSaid++;
    return TRUE;
}
static void fakeLog(const char* line) {
    if (strlen(g_logged) > sizeof(g_logged) / 2) g_logged[0] = 0;
    const size_t n = strlen(g_logged);
    snprintf(g_logged + n, sizeof(g_logged) - n, "%s\n", line);
}
static void gearboxIs(uint8_t* gb, int count, int first, int reverse, int engaged, int lo, int hi) {
    memset(gb, 0, 0x100);
    setI32(gb, kCount, count), setI32(gb, kFirst, first), setI32(gb, kReverse, reverse);
    setI32(gb, kEngaged, engaged), setI32(gb, kLowest, lo), setI32(gb, kHighest, hi);
    const float* r = g_ratios;
    memcpy(gb + kRatios, &r, 8);
}
static float update(uint8_t* gb) {
    return hkGearbox(gb, 0.5f, 90.f, 700.f, 350.f, 1, 2.f, 0, 0, 0, 0, 0, 0, 4.f);
}
static const char* tryGearboxHook() {  // as on a fresh load
    g_hookWhy = nullptr, g_hookId = 0, g_original = nullptr;
    return hookGearbox();
}
static bool has(const char* text, const char* part) { return text && strstr(text, part) != nullptr; }

static void gearboxTests() {
    g_image = static_cast<uint8_t*>(mmap(nullptr, kImageSize, PROT_READ | PROT_WRITE | PROT_EXEC,
                                         MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0));
    if (g_image == MAP_FAILED) {
        CHECK(false, "memory for the stand-in game image");
        return;
    }
    uint8_t* fn = g_image + kGearboxUpdate;
    memcpy(fn, kGearboxHead, 8);
    absJump(g_image + kGuidToVehicle, reinterpret_cast<void*>(&guidToVehicle));
    absJump(g_image + kVehicleToC10, reinterpret_cast<void*>(&vehicleToC10));
    const uint32_t ecs = 0x51;
    memcpy(g_vehicle + 0x9C, &ecs, 4);
    gearboxIs(g_gb, 7, 1, 0, 1, 0, 6);  // a road car: reverse, six forward gears
    gearboxIs(g_other, 7, 1, 0, 1, 0, 6);
    pHookInstall = fakeHookInstall, pHookRemove = fakeHookRemove, pMemRead = fakeMemRead, pGameBase = fakeGameBase;
    pGameVersion = fakeGameVersion, pGameBuildName = fakeBuildName, pEmit = fakeEmit, pLog = fakeLog;
    const Ent car{77, 0};

    // what keeps the hook out
    g_stamp = 123, g_buildName = "Xbox Series 1.0.3.0";
    CHECK(has(tryGearboxHook(), "isn't 1.0.2.1") && !g_installs, "another game build: not hooked");
    CHECK(has(g_logged, "Xbox Series 1.0.3.0, timestamp 123"), "and the log says what ViceHook calls this build");
    g_stamp = 1794606036u, g_buildName = "";
    CHECK(hookGearbox() != nullptr && !g_installs, "asked once a load: the answer stays");
    fn[0] = 0x48;
    CHECK(has(tryGearboxHook(), "isn't where") && !g_installs, "the update starts with other bytes: not hooked");
    fn[0] = 0xE9;
    CHECK(has(tryGearboxHook(), "another mod") && !g_installs, "a jump there already: another mod's, not hooked");
    memcpy(fn, kGearboxHead, 8);
    g_image[kVehicleToC10] = 0xCC;
    CHECK(has(tryGearboxHook(), "from a car to its gearbox") && !g_installs, "no function where one is called");
    absJump(g_image + kVehicleToC10, reinterpret_cast<void*>(&vehicleToC10));
    g_refuse = true;
    CHECK(has(tryGearboxHook(), "refused") && !g_installs, "ViceHook refuses the hook: said so");
    g_refuse = false, g_noOriginal = true;
    CHECK(has(tryGearboxHook(), "no way to call") && g_removes == 1, "no original to call: the hook comes out again");
    g_noOriginal = false;
    g_updates = 0;
    CHECK(update(g_gb) == 0.f && g_updates == 0, "the detour with no original to call yet: a step skipped, no crash");

    // the build known by its name alone, then by its timestamp alone
    g_stamp = 5, g_buildName = "Xbox Series 1.0.2.1";
    CHECK(tryGearboxHook() == nullptr, "hooked: the build known by name");
    g_stamp = 1794606036u, g_buildName = "";
    CHECK(tryGearboxHook() == nullptr && g_original == reinterpret_cast<void*>(&gameUpdate),
          "hooked: the build known by its timestamp");

    // the player's car: found, and what the mod is told
    state("{\"cap\":0,\"hide\":0,\"gear\":3,\"native\":1}");
    g_testNow += 150;
    nativeTick(car, true, g_testNow);
    CHECK(g_gearbox.load() == g_gb, "the player's gearbox is found");
    CHECK(has(g_json, "\"ok\":true,\"count\":6,\"gear\":1"), "the mod is told: six gears, in first");

    // the held gear: both limits on it for the call, put back after it
    CHECK(update(g_gb) == 7.f, "the update's arguments and result pass through");
    CHECK(g_lowSeen == 3 && g_highSeen == 3, "the game may only pick third during the call");
    CHECK(i32(g_gb, kEngaged) == 3, "and takes it");
    CHECK(i32(g_gb, kLowest) == 0 && i32(g_gb, kHighest) == 6, "the limits are back as they were after it");
    update(g_other);
    CHECK(g_lowSeen == 0 && g_highSeen == 6 && i32(g_other, kEngaged) == 6, "a traffic car's gearbox is left alone");
    state("{\"cap\":0,\"hide\":0,\"gear\":1,\"native\":1}");
    g_wants = 0;
    update(g_gb);
    CHECK(g_lowSeen == 0 && g_highSeen == 1 && i32(g_gb, kEngaged) == 0, "held in first, reverse stays allowed");
    g_wants = 6;
    state("{\"cap\":0,\"hide\":0,\"gear\":9,\"native\":1}");
    update(g_gb);
    CHECK(g_lowSeen == 6 && g_highSeen == 6, "a gear over the top one: the top one");
    setI32(g_gb, kHighest, 2);
    state("{\"cap\":0,\"hide\":0,\"gear\":5,\"native\":1}");
    update(g_gb);
    CHECK(g_lowSeen == 2 && g_highSeen == 2 && i32(g_gb, kHighest) == 2, "the game's own cap on the gears wins");
    setI32(g_gb, kHighest, 6), setI32(g_gb, kLowest, 1);
    state("{\"cap\":0,\"hide\":0,\"gear\":1,\"native\":1}");
    update(g_gb);
    CHECK(g_lowSeen == 1 && g_highSeen == 1, "reverse the game itself doesn't allow isn't opened");
    setI32(g_gb, kLowest, 0);
    state("{\"cap\":0,\"hide\":0,\"gear\":2,\"native\":1}");
    g_updateCaps = true;
    update(g_gb);
    CHECK(i32(g_gb, kHighest) == 4 && i32(g_gb, kLowest) == 0, "a limit the update set during the call is kept");
    g_updateCaps = false;
    setI32(g_gb, kHighest, 6);

    // nothing held: the mod silent, no gear asked for, the player out
    g_testNow += 401;
    update(g_gb);
    CHECK(g_lowSeen == 0 && g_highSeen == 6, "0.4 s after the mod's last word the gearbox is the game's again");
    state("{\"cap\":0,\"hide\":0,\"gear\":0,\"native\":1}");
    update(g_gb);
    CHECK(g_lowSeen == 0 && g_highSeen == 6, "no gear asked for: the game's own choice");
    state("{\"cap\":0,\"hide\":0,\"gear\":4,\"native\":1}");
    g_testNow += 150;
    nativeTick(car, false, g_testNow);
    update(g_gb);
    CHECK(g_gearbox.load() == nullptr && g_highSeen == 6, "not driving: let go");
    CHECK(g_holdGear.load() == 4, "(the gear to hold stays the mod's to set)");
    state("{\"cap\":0,\"hide\":0,\"gear\":4,\"native\":0}");
    g_testNow += 150;
    nativeTick(car, true, g_testNow);
    CHECK(g_gearbox.load() == nullptr, "the switch off: let go");

    // cars it stays off
    state("{\"cap\":0,\"hide\":0,\"gear\":2,\"native\":1}");
    gearboxIs(g_gb, 2, 1, 0, 1, 0, 1);
    g_testNow += 150;
    nativeTick(car, true, g_testNow);
    CHECK(g_gearbox.load() == nullptr && has(g_json, "\"ok\":false") && has(g_json, "one gear"), "a one-gear car");
    gearboxIs(g_gb, 7, 1, 0, 1, 0, 6);
    g_gb[kNoGears] = 1;
    g_testNow += 150;
    nativeTick(car, true, g_testNow);
    CHECK(g_gearbox.load() == nullptr && has(g_json, "no gears"), "an electric car");
    gearboxIs(g_gb, 7, 1, 0, 9, 0, 6);
    g_testNow += 150;
    nativeTick(car, true, g_testNow);
    CHECK(g_gearbox.load() == nullptr && has(g_json, "doesn't look like a gearbox"), "something that isn't a gearbox");
    g_testNow += 150;
    nativeTick(Ent{5, 5}, true, g_testNow);
    CHECK(g_gearbox.load() == nullptr && has(g_json, "no gearbox the mod can find"), "a car the game has no gearbox for");
    CHECK(!strchr(strstr(g_json, "why\":\"") + 6, '\\') && strchr(strstr(g_json, "why\":\"") + 6, '"')[1] == '}',
          "the reason is plain text inside the JSON");

    // a reload: the gearbox let go and the hook taken out
    gearboxIs(g_gb, 7, 1, 0, 1, 0, 6);
    g_testNow += 150;
    nativeTick(car, true, g_testNow);
    CHECK(g_gearbox.load() == g_gb, "found again");
    // its reads, ten times a second (they were five guarded reads each time: his "performance impact" of Dec 22)
    {
        const auto ticks = [&](int n) {
            for (int i = 0; i < n; i++) {
                state("{\"cap\":0,\"hide\":0,\"gear\":3,\"native\":1}");
                g_testNow += 100, nativeTick(car, true, g_testNow);
            }
        };
        ticks(40);  // (every place has asked, and asked again)
        g_asks = 0;
        ticks(10);
        CHECK(g_asks <= 5 && g_gearbox.load() == g_gb, "a second of the gearbox's reads, the long way: each place asks at most once");
        pPages = fakePages, g_quick = QUICK_YES;
        g_testNow += 2 * kPeekMs + 16 * kPeekApart;
        state("{\"cap\":0,\"hide\":0,\"gear\":3,\"native\":1}");
        g_asks = 0;
        ticks(50);
        CHECK(g_asks == 0 && g_gearbox.load() == g_gb && has(g_json, "\"ok\":true"),
              "five seconds with Windows' quick answer: ViceHook not asked once, the gearbox found and told as before");
        gearboxIs(g_gb, 7, 1, 0, 9, 0, 6);
        ticks(2);
        CHECK(g_gearbox.load() == nullptr && has(g_json, "doesn't look like a gearbox"), "and what is read is what is there now");
        gearboxIs(g_gb, 7, 1, 0, 1, 0, 6);
        ticks(2);
        pPages = nullptr;
        CHECK(g_gearbox.load() == g_gb, "(found again)");
    }
    const int removes = g_removes;
    onUnload();
    CHECK(g_gearbox.load() == nullptr && g_removes == removes + 1 && g_hookId == 0, "unload: let go, the hook out");
}

// ---- the in-car view

// The game's code round the call: go(regs, call) loads every register the call's target may read, with the camera in
// rsi, and jumps to the call. The target (seenByGame) notes what it was given, and changes it all as a real one may.
struct Regs {
    uint64_t rax, rcx, rdx, r8, r9, r10, r11, rsi, rsp, back, flags;
    alignas(16) uint8_t xmm[6][16];
};
extern "C" {
Regs g_seen;       // what the game's function was called with
uint64_t g_goRsp;  // the stack at the call
void go(const Regs* regs, const void* call);
void seenByGame();
void goBack();
}
__asm__(R"(
.text
.globl go, seenByGame, goBack
go:
    pushq %rbx; pushq %rbp; pushq %r12; pushq %r13; pushq %r14; pushq %r15; subq $8, %rsp
    movq %rsi, %rbx
    movq %rdi, %rbp
    movdqu 0x60(%rbp), %xmm0; movdqu 0x70(%rbp), %xmm1; movdqu 0x80(%rbp), %xmm2
    movdqu 0x90(%rbp), %xmm3; movdqu 0xA0(%rbp), %xmm4; movdqu 0xB0(%rbp), %xmm5
    movq 0x00(%rbp), %rax; movq 0x08(%rbp), %rcx; movq 0x10(%rbp), %rdx; movq 0x18(%rbp), %r8
    movq 0x20(%rbp), %r9; movq 0x28(%rbp), %r10; movq 0x30(%rbp), %r11; movq 0x38(%rbp), %rsi
    movq %rsp, g_goRsp(%rip)
    stc
    jmpq *%rbx
goBack:
    addq $8, %rsp; popq %r15; popq %r14; popq %r13; popq %r12; popq %rbp; popq %rbx
    ret
seenByGame:
    movq %rax, 0x00+g_seen(%rip); movq %rcx, 0x08+g_seen(%rip); movq %rdx, 0x10+g_seen(%rip)
    movq %r8, 0x18+g_seen(%rip); movq %r9, 0x20+g_seen(%rip); movq %r10, 0x28+g_seen(%rip)
    movq %r11, 0x30+g_seen(%rip); movq %rsi, 0x38+g_seen(%rip); movq %rsp, 0x40+g_seen(%rip)
    pushfq; popq %rax; movq %rax, 0x50+g_seen(%rip)
    movq (%rsp), %rax; movq %rax, 0x48+g_seen(%rip)
    movdqu %xmm0, 0x60+g_seen(%rip); movdqu %xmm1, 0x70+g_seen(%rip); movdqu %xmm2, 0x80+g_seen(%rip)
    movdqu %xmm3, 0x90+g_seen(%rip); movdqu %xmm4, 0xA0+g_seen(%rip); movdqu %xmm5, 0xB0+g_seen(%rip)
    xorl %ecx, %ecx; xorl %edx, %edx; pxor %xmm0, %xmm0
    ret
)");
static_assert(offsetof(Regs, xmm) == 0x60 && offsetof(Regs, back) == 0x48 && offsetof(Regs, flags) == 0x50, "as the code has it");

static void farJump(uint8_t* at, void* to) {  // jmp [rip+0]: no register changed
    at[0] = 0xFF, at[1] = 0x25, memset(at + 2, 0, 4);
    memcpy(at + 6, &to, 8);
}

static uint8_t g_cam[0x1C00];   // the game's first-person camera
static uint8_t g_view[0x100];   // the component that holds the view
static bool g_noView, g_viewStuck;
static void* fakeViewState() { return g_noView ? nullptr : g_view; }
static int32_t viewMode() { return i32(g_view, kViewMode); }
static int32_t viewRequest() { return i32(g_view, kViewRequest); }
static void gameView() {  // the game's own frame: a request is taken up, "no request" changes nothing
    if (!g_viewStuck && viewRequest() >= 0) setI32(g_view, kViewMode, viewRequest());
}
template <class T> static void put(uintptr_t rva, T v) { memcpy(g_image + rva, &v, sizeof(v)); }

// A car driven on a flat road: heading, place (kept as the game keeps it) and speed.
struct Drive {
    double x = 5, y = 5, z = 20, head = 0;
    uint32_t ms = 500000;
    // one frame: V m/s, sliding SLIDE degrees (+ = to the right of the nose), turning TURN degrees a second (+ = right)
    void frame(double v, double slide, double turn, double dt = 1 / 60.0) {
        head += turn * dt / 57.29577951;
        const double way = head + slide / 57.29577951;
        x += v * std::sin(way) * dt, y += v * std::cos(way) * dt;
        carry += dt * 1000;
        const auto whole = uint32_t(carry);
        carry -= whole, ms += whole;
        put(kGameMs, ms), put(kGameStep, float(dt));
        place(g_vehicle + 0x40, 0, 0);
        camera();
    }
    void camera() { place(g_cam + 0x20, 0.4, 1.1, off); }  // the game works its camera out: the seat's view
    double carry = 0;
    double off = 0;  // degrees the game's own view looks to the right of the nose

private:
    void place(uint8_t* out, double side, double up, double round = 0) const {
        Pose p{};
        const float s = float(std::sin(head + round / 57.29577951)), c = float(std::cos(head + round / 57.29577951));
        p.right = {c, -s, 0, 0}, p.forward = {s, c, 0, 0}, p.up = {0, 0, 1, 0};
        const double px = x + side * std::cos(head), py = y - side * std::sin(head);
        const int sx = int(std::floor(px / 32)), sy = int(std::floor(py / 32));
        p.at = {float(px - 32.0 * sx), float(py - 32.0 * sy), float(z + up), int16_t(sx), int16_t(sy)};
        memcpy(out, &p, sizeof(p));
    }
};
static Pose camPose() {
    Pose p;
    memcpy(&p, g_cam + 0x20, sizeof(p));
    return p;
}
static Pose carPose() {
    Pose p;
    memcpy(&p, g_vehicle + 0x40, sizeof(p));
    return p;
}
static float turned() {  // how far the view looks to the right of the car's nose, degrees
    const Pose a = camPose(), b = carPose();
    return 57.29578f * std::atan2(neckfx::dot(a.forward.vec(), b.right.vec()), neckfx::dot(a.forward.vec(), b.forward.vec()));
}
static Regs g_regs;
static void finalize() {  // the game's frame: its camera finished through the call
    memset(&g_seen, 0, sizeof(g_seen));
    go(&g_regs, g_image + kFinalizeCall);
}
static bool passedOn() {
    return memcmp(&g_seen, &g_regs, offsetof(Regs, rsp)) == 0 && memcmp(g_seen.xmm, g_regs.xmm, sizeof(g_regs.xmm)) == 0 &&
           g_seen.rsp == g_goRsp - 8 && g_seen.back == reinterpret_cast<uint64_t>(g_image + kFinalizeCall + 5) &&
           (g_seen.flags & 1);
}
static const char* tryNeckHook() { return g_neckWhy = nullptr, hookNeck(); }
static void neck(const char* json) { onNeck("viceunleashed:neck", json, nullptr); }
static bool same(const Pose& a, const Pose& b) { return memcmp(&a, &b, sizeof(Pose)) == 0; }

static void inCarTests() {
    if (g_image == MAP_FAILED) return;
    const Ent car{77, 0};
    uint8_t* const call = g_image + kFinalizeCall;
    memcpy(call, kFinalizeCallBytes, 5);
    farJump(call + 5, reinterpret_cast<void*>(&goBack));
    farJump(g_image + kFinalize, reinterpret_cast<void*>(&seenByGame));
    absJump(g_image + kViewState, reinterpret_cast<void*>(&fakeViewState));
    const auto pointer = [](uint8_t* at, uintptr_t rva) {
        const auto p = reinterpret_cast<uint64_t>(g_image + rva);
        memcpy(at, &p, 8);
    };
    pointer(g_cam, kFirstPersonVtable), pointer(g_cam + kLookHelper, kLookVtable), pointer(g_view, kViewStateVtable);
    setI32(g_view, kViewMode, kThird), setI32(g_view, kViewRequest, kNoRequest);
    for (size_t i = 0; i < sizeof(g_regs); i++) reinterpret_cast<uint8_t*>(&g_regs)[i] = uint8_t(i * 37 + 11);
    g_regs.rsi = reinterpret_cast<uint64_t>(g_cam);
    pMemWrite = fakeMemWrite;
    uint8_t clean[16], now[16];
    memcpy(clean, call - 1, 16);
    const auto untouched = [&] { return memcpy(now, call - 1, 16), memcmp(clean, now, 16) == 0; };
    Drive d;
    d.frame(0, 0, 0);
    finalize();
    CHECK(passedOn(), "(the stand-in call works on its own)");

    // nothing happens until the mod asks
    const auto tick = [&](bool driving = true) { g_testNow += 16, neckTick(car, driving, g_testNow), gameView(); };
    g_writes = g_viewSaid = 0;
    for (int i = 0; i < 40; i++) tick();
    CHECK(untouched() && !g_writes && !g_viewSaid && !g_neckIn, "not asked for: the game's code and view untouched, nothing said");

    // what keeps the hook out
    g_stamp = 123, g_buildName = "Xbox Series 1.0.3.0";
    neck("{\"in\":1,\"look\":1}");
    g_neckWhy = nullptr;
    tick();
    CHECK(untouched() && !g_writes && has(g_viewJson, "\"ok\":false") && has(g_viewJson, "isn't 1.0.2.1"),
          "another game build: nothing changed, and the mod is told why");
    CHECK(!strchr(g_viewJson, '\\') && strlen(g_viewJson) < 159, "the reason fits, as plain text inside the JSON");
    g_stamp = 1794606036u, g_buildName = "";
    const int32_t theirs = 0x1234;
    memcpy(call + 1, &theirs, 4);
    CHECK(has(tryNeckHook(), "another mod") && memcmp(call + 1, &theirs, 4) == 0, "another mod has the call: left to it");
    call[0] = 0x90;
    CHECK(has(tryNeckHook(), "isn't where"), "other code there: not hooked");
    memcpy(call, kFinalizeCallBytes, 5);
    g_image[kViewState] = 0xCC;
    CHECK(has(tryNeckHook(), "a function") && untouched(), "no function where one is called: not hooked");
    absJump(g_image + kViewState, reinterpret_cast<void*>(&fakeViewState));
    pMemWrite = nullptr;
    CHECK(has(tryNeckHook(), "too old") && untouched(), "a ViceHook without memWrite: not hooked");
    pMemWrite = fakeMemWrite;
    CHECK(hookNeck() != nullptr, "asked once a load: the answer stays");

    // asked for: hooked, first person asked for, and the mod is told when it's there
    g_neckWhy = nullptr, g_viewJson[0] = 0, g_testNow += 200;
    neck("{\"in\":1,\"look\":1}");
    tick();
    CHECK(g_neckIn && call[0] == 0xE8 && !untouched(), "hooked: still a call");
    memcpy(now, call - 1, 16);
    CHECK(memcmp(now, clean, 2) == 0 && memcmp(now + 6, clean + 6, 10) == 0, "only the 4 bytes of where it goes changed");
    CHECK(viewRequest() == kFirstPerson && has(g_viewJson, "\"ok\":true,\"first\":false"), "first person asked for");
    tick();
    CHECK(viewMode() == kFirstPerson && has(g_viewJson, "\"first\":true"), "and the mod is told once it's there");
    CHECK(g_neckCar.load() == g_vehicle, "the player's car is known");
    g_writes = g_viewSaid = 0;
    for (int i = 0; i < 60; i++) neck("{\"in\":1,\"look\":1}"), tick();
    CHECK(g_writes == 0 && g_viewSaid >= 4 && g_viewSaid <= 5, "a second on: nothing written again, told five times");

    // the call through the thunk
    finalize();
    CHECK(passedOn(), "every register, the flags and the stack reach the game's function as they were");
    const auto run = [&](double secs, double v, double slide, double turn, double dt = 1 / 60.0) {
        for (double t = 0; t < secs; t += dt) d.frame(v, slide, turn, dt), finalize();
    };
    run(1, 0, 0, 0);
    Pose before = camPose();
    d.camera();
    CHECK(same(before, camPose()), "standing still: the camera isn't written to at all");
    run(3, 18, 0, 0);
    CHECK(std::fabs(turned()) < 0.05f, "straight on: the view is straight on");
    run(3, 14, -40, 40);
    CHECK(turned() < -12 && turned() > -25, "sliding left: the head turns left, into the slide");
    CHECK(passedOn(), "registers as they were with the lean put on too");
    CHECK(sound(camPose()) && std::fabs(neckfx::dot(camPose().up.vec(), camPose().forward.vec())) < 1e-4f,
          "the view's axes stay square");
    Pose p = camPose();
    const float left = turned();
    d.camera();
    const Pose seat = camPose();
    const float moveX = p.at.x - seat.at.x + 32 * (p.at.sx - seat.at.sx), moveY = p.at.y - seat.at.y + 32 * (p.at.sy - seat.at.sy);
    CHECK(std::hypot(moveX, moveY) > 0.0005f && std::hypot(moveX, moveY) < 0.03f, "the head moves by millimetres");
    finalize();
    CHECK(same(p, camPose()), "the same frame finished twice (or the game paused): the same view");
    run(3, 14, 40, -40);
    CHECK(turned() > 12 && std::fabs(turned() + left) < 2.5f, "sliding right: the head swings over to the right, as far");

    // the player looks round, aims, or has the phone: the view is the game's
    put(kGameMs, d.ms);
    g_cam[kLookedAt + 4] = 1;
    run(0.5, 14, 40, -40);
    CHECK(std::fabs(turned()) < 0.4f, "the player looks round: the head's look is taken off");
    g_cam[kLookedAt + 4] = 0;
    memcpy(g_cam + kLookedAt, &d.ms, 4);
    run(1.4, 14, 40, -40);
    CHECK(std::fabs(turned()) < 0.4f, "and stays off a moment after");
    run(1.5, 14, 40, -40);
    CHECK(turned() > 12, "then it comes back");
    neck("{\"in\":1,\"look\":0}");
    run(0.5, 14, 40, -40);
    CHECK(std::fabs(turned()) < 0.4f, "aiming or on the phone (the mod says so): no look");
    neck("{\"in\":1,\"look\":1}");
    run(1.5, 14, 40, -40);
    CHECK(turned() > 12, "and back");

    // the menu's options
    neck("{\"in\":1,\"look\":1,\"slide\":0.8,\"track\":0.7,\"steer\":0,\"far\":20}");
    run(4, 14, 40, -40);
    const float wide = turned();
    neck("{\"in\":1,\"look\":1,\"slide\":0.3,\"track\":0.7,\"steer\":0,\"far\":20}");
    run(4, 14, 40, -40);
    CHECK(wide > turned() + 8 && turned() > 5, "slide following amount: more looks further into the slide");
    neck("{\"in\":1,\"look\":1,\"slide\":0,\"track\":0,\"steer\":0,\"far\":20}");
    run(4, 14, 40, -40);
    CHECK(std::fabs(turned()) < 0.4f, "all of it off: no look at all, only the body's lean");
    const auto bend = [&](const char* json) { return neck(json), run(5, 18, 0, 25), turned(); };
    const float shortLook = bend("{\"in\":1,\"look\":1,\"slide\":0.5,\"track\":0.7,\"steer\":0,\"far\":10}");
    const float longLook = bend("{\"in\":1,\"look\":1,\"slide\":0.5,\"track\":0.7,\"steer\":0,\"far\":40}");
    CHECK(shortLook > 2 && longLook > shortLook * 2, "track following: into the bend, further with a longer distance");
    const float steered = bend("{\"in\":1,\"look\":1,\"slide\":0.5,\"track\":0,\"steer\":1.4,\"far\":20}");
    const float half = bend("{\"in\":1,\"look\":1,\"slide\":0.5,\"track\":0,\"steer\":0.7,\"far\":20}");
    CHECK(half > 0.5f && std::fabs(steered - 2 * half) < 0.5f, "steering following, for when track following is off");
    neck("{\"in\":1,\"look\":1,\"slide\":99,\"track\":-4,\"steer\":1e9,\"far\":0}");
    CHECK(g_neckSlide.load() == 1.f && g_neckTrack.load() == 0.f && g_neckSteer.load() == 2.f && g_neckFar.load() == 10.f,
          "options out of range are brought into it");
    neck("{\"in\":1,\"look\":1}");
    CHECK(g_neckSlide.load() == 0.5f && g_neckTrack.load() == 0.7f && g_neckSteer.load() == 0.f && g_neckFar.load() == 20.f,
          "none given: NeckFX's own defaults");
    run(4, 14, 40, -40);

    // how fast the look follows, and from how small a slide (his word, Dec 23: "the camera is not going as fast as
    // the actual drift is happening ... going from left to right on a big drift")
    {
        const auto swing = [&](const char* json) {  // settled in a slide to the right, then 0.3 s into one to the left
            neck(json), run(4, 14, 40, -40);
            const float from = turned();
            return run(0.3, 14, -40, 40), from - turned();
        };
        const float slow = swing("{\"in\":1,\"look\":1}");
        const float same1 = swing("{\"in\":1,\"look\":1,\"sspeed\":1,\"from\":1,\"tspeed\":1,\"stspeed\":1}");
        const float quick = swing("{\"in\":1,\"look\":1,\"sspeed\":4}");
        CHECK(std::fabs(slow - same1) < 0.02f, "the speeds at 1: NeckFX's own, to two hundredths of a degree");
        CHECK(slow > 2 && quick > slow * 1.8f, "slide speed 4: the look is across much sooner");
        const auto small = [&](const char* json) { return neck(json), run(4, 14, 9, -9), std::fabs(turned()); };
        const float never = small("{\"in\":1,\"look\":1,\"from\":2}"), own = small("{\"in\":1,\"look\":1}");
        const float early = small("{\"in\":1,\"look\":1,\"from\":0}");
        CHECK(early > own + 0.3f && own >= never, "slide starts at: lower looks into a smaller slide");
        neck("{\"in\":1,\"look\":1,\"sspeed\":99,\"from\":-3,\"tspeed\":0,\"stspeed\":1e9,\"view\":7}");
        CHECK(g_optSlidePace.load() == 8.f && g_optSlideFrom.load() == 0.f && g_optRoadPace.load() == 0.1f &&
              g_optSteerPace.load() == 8.f && g_optView.load() == 3, "out of range: brought into it");
        neck("{\"in\":1,\"look\":1}");
        CHECK(g_optSlidePace.load() == 1.f && g_optSlideFrom.load() == 1.f && g_optView.load() == 0, "none given: as before");
    }

    // the hood and bumper views: the game's own first-person camera, moved onto the car's middle line
    {
        const auto place = [&](const char* json) {  // where the view is from the bare camera, in the car's axes
            neck(json), run(2, 14, 40, -40);
            const Pose with = camPose();
            const float look = turned();
            d.camera();
            const Pose bare = camPose();
            Pose car;
            memcpy(&car, g_vehicle + 0x40, sizeof(car));
            const neckfx::Vec by = {with.at.x - bare.at.x + 32.f * (with.at.sx - bare.at.sx),
                                    with.at.y - bare.at.y + 32.f * (with.at.sy - bare.at.sy), with.at.z - bare.at.z};
            const neckfx::Vec eyes = {bare.at.x - car.at.x + 32.f * (bare.at.sx - car.at.sx),
                                      bare.at.y - car.at.y + 32.f * (bare.at.sy - car.at.sy), bare.at.z - car.at.z};
            struct At { float right, ahead, up, side, look, seat; };
            return At{neckfx::dot(by, car.right.vec()), neckfx::dot(by, car.forward.vec()), neckfx::dot(by, car.up.vec()),
                      neckfx::dot(eyes, car.right.vec()), look, neckfx::dot(eyes, car.forward.vec())};
        };
        const auto hood = place("{\"in\":1,\"look\":1,\"view\":1}");
        CHECK(std::fabs(hood.ahead - kHoodAhead) < 0.005f && std::fabs(hood.up + kHoodDown) < 0.005f,
              "the hood view: ahead of the driver's eyes and a little below, to the millimetres");
        CHECK(std::fabs(hood.right + hood.side) < 0.005f, "on the car's middle line, whichever side the wheel is on");
        CHECK(std::fabs(hood.look) < 0.01f, "and it is fixed to the car: in a slide it looks where the nose points");
        const auto bumper = place("{\"in\":1,\"look\":1,\"view\":2}");
        CHECK(std::fabs(bumper.ahead - kBumperAhead) < 0.005f && std::fabs(bumper.up + kBumperDown) < 0.005f,
              "the bumper view: further ahead and lower");
        const auto raised = place("{\"in\":1,\"look\":1,\"view\":2,\"up\":0.2,\"fwd\":-0.5}");
        CHECK(std::fabs(raised.ahead - kBumperAhead + 0.5f) < 0.02f && std::fabs(raised.up + kBumperDown - 0.2f) < 0.02f,
              "the menu's height and forward move it from there");
        // a boat's bow: so many metres ahead of its middle, wherever in the boat the driver sits
        const auto bow = place("{\"in\":1,\"look\":1,\"view\":3,\"bow\":8.5}");
        const auto nearer = place("{\"in\":1,\"look\":1,\"view\":3,\"bow\":6,\"bowup\":0.5}");
        CHECK(std::fabs(bow.ahead + bow.seat - 8.5f) < 0.01f && std::fabs(bow.up + kBowDown) < 0.01f &&
              std::fabs(bow.right + bow.side) < 0.01f, "the bow view: 8.5 m ahead of the middle, a little under the eyes");
        CHECK(std::fabs(bow.ahead - nearer.ahead - 2.5f) < 0.02f && std::fabs(nearer.up - bow.up - 0.5f) < 0.02f,
              "and the menu moves it");
        sayHello();
        CHECK(has(g_helloJson, "\"bow\":true"), "the hello says the plugin has it");
        const auto seat = place("{\"in\":1,\"look\":1}");
        CHECK(std::hypot(seat.right, seat.ahead) < 0.03f, "the driver's seat again: the head's few millimetres");
        run(4, 14, 40, -40);
        CHECK(sound(camPose()), "the view's axes sound through it all");
    }

    // a view fixed to the car stays on the nose whatever the game's own view does; the player's own look is his
    {
        neck("{\"in\":1,\"look\":1,\"view\":1}");
        d.off = 9;
        run(1, 14, 0, 30);
        CHECK(std::fabs(turned()) < 0.01f, "the hood view, with the game's own view 9 degrees off the nose in a turn: held on the nose");
        put(kGameMs, d.ms);
        g_cam[kLookedAt + 4] = 1;
        run(0.5, 14, 0, 30);
        CHECK(std::fabs(turned() - 9) < 0.05f, "the player looks round: the view is his");
        g_cam[kLookedAt + 4] = 0;
        memcpy(g_cam + kLookedAt, &d.ms, 4);
        run(1.4, 14, 0, 30);
        CHECK(std::fabs(turned() - 9) < 0.05f, "and stays his a moment after");
        float jolt = 0, last = turned();
        for (int i = 0; i < 60; i++) {
            d.frame(14, 0, 30), finalize();
            jolt = std::max(jolt, std::fabs(turned() - last)), last = turned();
        }
        CHECK(std::fabs(turned()) < 0.01f && jolt < 0.6f, "then it is taken back onto the nose, half a degree a frame at the most");
        d.off = 170;
        run(1 / 60.0, 14, 0, 30);
        CHECK(std::fabs(turned() - 170) < 0.05f, "the game looks behind: let go at once, as the game cuts there");
        d.off = 0;
        run(1, 14, 0, 30);
        CHECK(std::fabs(turned()) < 0.01f, "and on the nose again after it");
        neck("{\"in\":1,\"look\":1,\"view\":2,\"slide\":1,\"track\":1,\"inertia\":2}");
        run(3, 14, 40, -40);
        CHECK(std::fabs(turned()) < 0.01f, "the bumper view with every look and the inertia at their fullest: nothing swings");
        neck("{\"in\":1,\"look\":1}");
        run(1, 14, 0, 0);
    }

    // a weapon out in the views from inside (aimInside)
    {
        const auto looksUp = [] { return std::asin(double(camPose().forward.z)) * 57.29578; };
        const auto from = [] {  // the camera from the car: ahead, to the right, up
            const Pose c = camPose(), b = carPose();
            const neckfx::Vec v{c.at.x - b.at.x + 32.f * (c.at.sx - b.at.sx), c.at.y - b.at.y + 32.f * (c.at.sy - b.at.sy), c.at.z - b.at.z};
            return neckfx::Vec{neckfx::dot(v, b.forward.vec()), neckfx::dot(v, b.right.vec()), v.z};
        };
        for (int which = 0; which < 5; which++) {  // (4: the rider's, on a bike)
            const int view = which % 4;
            char json[160], what[160];
            snprintf(json, sizeof json, "{\"in\":1,\"look\":1,\"view\":%d,\"slide\":0.6,\"inertia\":1,\"bow\":3,\"rider\":%d}", view, which == 4);
            neck(json), d.off = 0;
            put(kGameMs, d.ms);
            run(2, 14, 0, 0);
            const Pose seat = camPose();
            const neckfx::Vec rest = from();
            double jolt = 0, hop = 0;
            // (the game's own view goes round under the same stick, as far as it lets it, and comes back by itself later)
            const auto aim = [&](const char* more, double secs, double v, double turn, double stick = 0) {
                for (double t = 0; t < secs; t += 1 / 60.0) {
                    const Pose was = camPose();
                    const neckfx::Vec at = from();
                    d.off = std::clamp(d.off + stick * 2, -120.0, 120.0);
                    if (stick != 0) g_cam[kLookedAt + 4] = 1;
                    else g_cam[kLookedAt + 4] = 0, d.off -= std::clamp(d.off, -1.5, 1.5);
                    if (more) {
                        char word[128];
                        snprintf(word, sizeof word, "{\"top\":0.75%s}", more);
                        onAim("viceunleashed:aim", word, nullptr);
                    }
                    d.frame(v, 0, turn), finalize();
                    jolt = std::max(jolt, std::acos(std::min(1.0, double(neckfx::dot(was.forward.vec(), camPose().forward.vec())))) * 57.29578);
                    const neckfx::Vec m = from() + at * -1.f;
                    hop = std::max(hop, double(std::sqrt(neckfx::dot(m, m))));
                }
            };
            const auto check = [&](bool good, const char* says) { snprintf(what, sizeof what, "a weapon out, view %d: %s", which, says); CHECK(good, what); };
            aim(",\"orb\":2", 1, 14, 0);
            check(std::fabs(turned()) < 0.1, "the stick alone: on the nose still");
            aim(",\"orb\":2,\"sx\":1", 1.5, 14, 0, 1);
            check(turned() > 60, "the stick to the right: it turns right");
            aim(",\"orb\":2,\"sx\":1", 1.2, 0, 0, 1);
            check(std::fabs(turned()) > 150 || turned() < 0, "and all the way round");
            for (int i = 0; i < 300 && std::fabs(turned()) < 165; i++) aim(",\"orb\":2,\"sx\":1", 1 / 60.0, 0, 0, 1);
            const neckfx::Vec back = from();
            if (view) check(back.z > 0.9f && std::fabs(back.x) < 1.2f, "looking back: from over the roof");
            else check(std::fabs(back.x - rest.x) < 0.1f && std::fabs(back.z - rest.z) < 0.1f, "looking back: the eyes stay where they are");
            aim(",\"orb\":2,\"sy\":1", 2, 0, 0);
            check(std::fabs(looksUp() - 35) < 0.3, "up to its end");
            aim(",\"orb\":3", 0.3, 14, 60);
            const Pose held = camPose();
            aim(",\"orb\":3", 2, 14, 60);
            check(neckfx::dot(held.forward.vec(), camPose().forward.vec()) > 0.99999f, "firing while the car turns: the aim stands still");
            onAim("viceunleashed:aim", "{\"orb\":0}", nullptr);
            aim(nullptr, 6, view & 1 ? 0 : 14, 0);
            check(std::fabs(turned()) < 0.1 && std::fabs(looksUp()) < 0.1 && !g_inAim.in, "away: the view as it was");
            const neckfx::Vec now = from() + rest * -1.f;
            check(std::sqrt(neckfx::dot(now, now)) < 0.01f && g_inAim.nose == 0, "and where it was");
            check(jolt < 4.5 && hop < (view > 1 ? 0.2 : 0.12), "no frame jumps on the way");
            printf("     view %d: the most in one frame %.2f degrees, %.3f m\n", which, jolt, hop);
            (void)seat;
        }
        // he looks round as he takes it out, and the seat's view begins there
        neck("{\"in\":1,\"look\":1,\"view\":0}");
        run(1, 14, 0, 0);
        g_cam[kLookedAt + 4] = 1, d.off = 70;
        run(1, 14, 0, 0);
        for (int i = 0; i < 60; i++) onAim("viceunleashed:aim", "{\"orb\":2}", nullptr), d.frame(14, 0, 0), finalize();
        CHECK(std::fabs(turned() - 70) < 1, "taken out while he looks aside: the view stays there");
        g_cam[kLookedAt + 4] = 0, d.off = 0;
        onAim("viceunleashed:aim", "{\"orb\":0}", nullptr);
        run(5, 14, 0, 0);
        neck("{\"in\":1,\"look\":1}");
        run(1, 14, 0, 0);
        before = camPose();
    }

    // the head by inertia (neckfx.h): what the mod says reaches it
    {
        const auto bend = [&](const char* json) { return neck(json), run(8, 18, 0, 25), turned(); };  // (0.436 rad/s to the right)
        const float behind = bend("{\"in\":1,\"look\":1,\"slide\":0.6,\"track\":0,\"steer\":0,\"inertia\":1}");
        CHECK(std::fabs(behind + 0.3f * 0.07f * 25) < 0.06f, "inertia, in a long bend to the right: the view is half a degree behind the nose, not into the bend");
        const float held = bend("{\"in\":1,\"look\":1,\"slide\":0.6,\"track\":0,\"steer\":0,\"inertia\":1,\"qhold\":1}");
        const float more = bend("{\"in\":1,\"look\":1,\"slide\":0.6,\"track\":0,\"steer\":0,\"inertia\":1,\"qhold\":1,\"qswing\":0.14}");
        CHECK(std::fabs(held + 0.07f * 25) < 0.06f && std::fabs(more + 0.14f * 25) < 0.12f,
              "its own numbers said by the mod (neck_tune) are taken while it runs: all of the lag held, then twice the lag");
        const float full = bend("{\"in\":1,\"look\":1,\"slide\":0.6,\"track\":0,\"steer\":0,\"inertia\":2}");
        CHECK(std::fabs(full - 2 * behind) < 0.06f, "twice the inertia: twice as far behind");
        d.camera();
        const Pose bare = camPose();
        finalize();
        const Pose with = camPose();
        Pose car;
        memcpy(&car, g_vehicle + 0x40, sizeof(car));
        const neckfx::Vec by = {with.at.x - bare.at.x + 32.f * (with.at.sx - bare.at.sx),
                                with.at.y - bare.at.y + 32.f * (with.at.sy - bare.at.sy), with.at.z - bare.at.z};
        const float out = neckfx::dot(by, car.right.vec());
        CHECK(out < -0.02f && out > -0.03f && with.up.z < 0.99999f, "and the head leans out of the bend, by 2 to 3 cm at twice the inertia, and tilts");
        // The game's own view comes round after the car: part of the swing at speed, held on the nose in a slow car, and
        // his own look is his at any speed
        neck("{\"in\":1,\"look\":1,\"slide\":0.6,\"track\":0,\"steer\":0,\"inertia\":1}");
        run(3, 18, 0, 0);
        d.off = 6, run(1, 18, 0, 0);
        const float fast = turned();
        run(3, 3, 0, 0);
        const float slow = turned();
        g_cam[kLookedAt + 4] = 1, run(1, 3, 0, 0);
        const float his = turned();
        g_cam[kLookedAt + 4] = 0, d.off = 0;
        CHECK(std::fabs(fast - 6) < 0.1f && std::fabs(slow) < 0.1f && std::fabs(his - 6) < 0.1f,
              "the game's own view 6 degrees off the nose: kept at 65 km/h, turned back at 11, left alone while he looks round");
        // with his look into a slide the head's turning is all the rule's: the game's own is off it at speed too
        neck("{\"in\":1,\"look\":1,\"track\":0,\"steer\":0,\"inertia\":1,\"velocity\":1.2,\"horizon\":0.3}");
        d.off = 6, run(3, 18, 0, 0);
        CHECK(std::fabs(turned()) < 0.1f, "the look of his Neck FX: the game's own 6 degrees are turned back at 65 km/h too");
        d.off = 0;
        {
            // the car rolled 10 degrees: the view takes 30 % of that off
            const float a = 10 / 57.29578f;
            d.frame(18, 0, 0);
            for (uint8_t* at : {g_vehicle + 0x40, g_cam + 0x20}) {
                Pose q;
                memcpy(&q, at, sizeof(q));
                const neckfx::Vec r = q.right.vec(), u = q.up.vec();
                q.right.set(r * std::cos(a) + u * -std::sin(a)), q.up.set(u * std::cos(a) + r * std::sin(a));
                memcpy(at, &q, sizeof(q));
            }
            finalize();
            const float roll = -std::asin(camPose().right.z) * 57.29578f;
            CHECK(std::fabs(roll - 7) < 0.15f, "horizon lock at 30 %: a car leaning 10 degrees shows 7");
            neck("{\"in\":1,\"look\":1,\"track\":0,\"steer\":0,\"inertia\":1}");
        }
        run(2, 18, 0, 0);
        neck("{\"in\":1,\"look\":1,\"smooth\":5,\"inertia\":-1,\"qswing\":9,\"qneck\":0}");
        run(0.1, 18, 0, 25);
        CHECK(g_optSmooth.load() == 2.f && g_optInertia.load() == 0.f, "out of range: brought into it");
        neck("{\"in\":1,\"look\":1}");
        CHECK(g_optSmooth.load() == 1.f && g_optInertia.load() == 0.f && std::isnan(g_tune[0].load()),
              "a mod that says neither: the smoothing as built, no inertia, the built-in numbers");
        sayHello();
        CHECK(has(g_helloJson, "\"inertia\":true"), "the hello says the plugin has it");
        run(4, 14, 40, -40);
    }

    // no jolts: put somewhere else, a break, a hitch, the square's edge
    float most = 0, was = turned();
    d.x += 3000, d.y -= 1700;
    for (int i = 0; i < 60; i++) {
        d.frame(14, 40, -40), finalize();
        most = std::max(most, std::fabs(turned() - was)), was = turned();
    }
    CHECK(most < 2.5f && sound(camPose()), "the car put 3 km away: no jolt in the view");
    d.ms += 5000;
    run(1 / 60.0, 14, 40, -40);
    CHECK(std::fabs(turned()) < 0.01f, "after a break (a shop, a loading screen) the head starts afresh");
    run(3, 14, 40, -40);
    CHECK(turned() > 12, "and follows again");
    most = 0, was = turned();
    for (int i = 0; i < 40; i++) {
        d.frame(14, 40, -40, i == 20 ? 0.12 : 1 / 60.0), finalize();
        most = std::max(most, std::fabs(turned() - was)), was = turned();
    }
    CHECK(most < 1.f, "a hitch of 0.12 s: no jolt");
    int edges = 0;
    float worst = 0;
    for (int i = 0; i < 1200; i++) {
        d.frame(14, 40, -40), finalize();
        const Pose with = camPose();
        d.camera();
        const Pose bare = camPose();
        edges += with.at.sx != bare.at.sx || with.at.sy != bare.at.sy;
        worst = std::max(worst, std::hypot(with.at.x - bare.at.x + 32.f * (with.at.sx - bare.at.sx),
                                           with.at.y - bare.at.y + 32.f * (with.at.sy - bare.at.sy)));
    }
    CHECK(worst < 0.03f, "the head never moves more than its few millimetres, over the edges of the game's squares too");
    const Packed over = moved({31.995f, 0.004f, 1, 4, -2}, {0.01f, -0.01f, 0.5f});
    CHECK(over.sx == 5 && std::fabs(over.x - 0.005f) < 1e-4f && over.sy == -3 && std::fabs(over.y - 31.994f) < 1e-4f && over.z == 1.5f,
          "a move over a square's edge goes into the next square");

    // ---- the rider's view on a bike (riderfx.h; rider_test.cpp has the rule itself): what the plugin makes of it
    {
        // A bike leaning LEAN degrees to the right with its nose NOSE degrees up, turning TURN degrees a second, and the
        // game's own camera on it: the rider's head, 0.25 m behind the bike's middle and 0.75 m over it, SIDE metres
        // to the right of that, looking LOOK degrees to the right of the nose.
        struct Bike { double lean = 0, nose = 0, turn = 0, side = 0, look = 0, v = 15; } b;
        const float rad = 1 / 57.29578f;
        const auto frame = [&] {
            d.frame(b.v, 0, b.turn);
            Pose car = carPose();
            const neckfx::Vec r0 = car.right.vec(), f0 = car.forward.vec(), z{0, 0, 1};
            const float cn = std::cos(float(b.nose) * rad), sn = std::sin(float(b.nose) * rad);
            const float cl = std::cos(float(b.lean) * rad), sl = std::sin(float(b.lean) * rad);
            const neckfx::Vec f = f0 * cn + z * sn, u0 = z * cn + f0 * -sn, r = r0 * cl + u0 * -sl, u = u0 * cl + r0 * sl;
            car.right.set(r), car.forward.set(f), car.up.set(u);
            memcpy(g_vehicle + 0x40, &car, sizeof(car));
            Pose cam = car;
            const float cs = std::cos(float(b.look) * rad), ss = std::sin(float(b.look) * rad);
            cam.forward.set(f * cs + r * ss), cam.right.set(r * cs + f * -ss);
            cam.at = moved(car.at, r * float(b.side) + f * -0.25f + u * 0.75f);
            memcpy(g_cam + 0x20, &cam, sizeof(cam));
            finalize();
        };
        const auto ride = [&](double secs) { for (int i = 0; i < int(std::lround(secs * 60)); i++) frame(); };
        const auto horizon = [] { return -std::asin(camPose().right.z) * 57.29578f; };   // degrees the view's right side is down
        const auto up = [] { return std::asin(camPose().forward.z) * 57.29578f; };
        const auto across = [&] {  // the camera's place to the right of the bike's middle, metres
            const Pose cam = camPose(), car = carPose();
            const neckfx::Vec by{cam.at.x - car.at.x + 32.f * (cam.at.sx - car.at.sx), cam.at.y - car.at.y + 32.f * (cam.at.sy - car.at.sy), cam.at.z - car.at.z};
            return neckfx::dot(by, car.right.vec());
        };
        const riderfx::Tune builtIn;
        static char told[400];
        const auto with = [](const char* format, double a = 0, double b = 0) { return snprintf(told, sizeof(told), format, a, b), told; };
        const char* const bike = "{\"in\":1,\"look\":1,\"slide\":0,\"track\":0,\"steer\":0,\"inertia\":1,\"qswing\":0,\"lean\":0.5,\"tilt\":0.5,"
                                 "\"push\":0.5,\"bumps\":0.5,\"rider\":1}";
        // a car's first person leans with the car, as it always did
        neck("{\"in\":1,\"look\":1,\"slide\":0,\"track\":0,\"steer\":0,\"inertia\":1}");
        b.lean = 30, ride(2);
        CHECK(std::fabs(horizon() - 30) < 0.5f, with("the mod doesn't say rider (a car, a boat): the view leans with it as it did (%.1f degrees)", double(horizon())));
        neck(bike);
        float fastest = 0, last = horizon();
        for (int i = 0; i < 120; i++) frame(), fastest = std::max(fastest, std::fabs(horizon() - last) * 60), last = horizon();
        CHECK(std::fabs(horizon() - 30 * builtIn.level) < 0.3f && std::fabs(turned()) < 0.05f,
              with("the mod says rider, on a bike leaning 30 degrees: the horizon takes %.1f degrees of it, and the view looks where the nose points", double(horizon())));
        b.lean = -30;
        fastest = 0, last = horizon();
        for (int i = 0; i < 120; i++) frame(), fastest = std::max(fastest, std::fabs(horizon() - last) * 60), last = horizon();
        CHECK(std::fabs(horizon() + 30 * builtIn.level) < 0.3f && fastest < 60 * builtIn.level / builtIn.calm,
              with("thrown over to 30 degrees the other way in one frame: the horizon goes there at %.0f degrees a second at the most", double(fastest)));
        // the game's own view against the bike: the rider's head turning and swinging with his steering
        b.lean = 0, ride(2);
        float turnedMost = 0, low = 9, high = -9;
        for (int i = 0; i < 240; i++) {
            b.look = 12 * std::sin(i * 0.126), b.side = 0.25 * std::sin(i * 0.126);
            frame();
            turnedMost = std::max(turnedMost, std::fabs(turned()));
            if (i >= 60) low = std::min(low, across()), high = std::max(high, across());
        }
        CHECK(turnedMost < 0.05f && high - low < 0.12f,
              with("the rider's head turns 12 degrees and swings 0.25 m either way with his steering: the view stays on the nose (%.3f degrees) and the camera moves %.3f m either way",
                   double(turnedMost), double(high - low) / 2));
        b.look = b.side = 0, ride(1);
        // his own look round
        b.look = 50;
        put(kGameMs, d.ms);
        g_cam[kLookedAt + 4] = 1;
        ride(0.5);
        CHECK(std::fabs(turned() - 50) < 0.1f, "he looks 50 degrees to the right: the view is his");
        g_cam[kLookedAt + 4] = 0;
        memcpy(g_cam + kLookedAt, &d.ms, 4);
        b.look = 20, ride(1.4);
        CHECK(std::fabs(turned() - 20) < 0.1f, "and stays his a moment after he lets go");
        ride(1);
        CHECK(std::fabs(turned()) < 0.05f, "then it is on the nose again, wherever the game's own view was left (20 degrees off)");
        b.look = 0, ride(0.5);
        // his aim: the mod says the head may not turn, and the view looks where the game's does, so the shot goes
        // where the middle of the picture is; the horizon stays the view's
        snprintf(told, sizeof(told), "%s", bike);
        memcpy(strstr(told, "\"look\":1"), "\"look\":0", 8);
        b.look = -18, b.lean = 30, neck(told), ride(1);
        const float aimed = turned(), level = horizon();
        b.look = 0, neck(bike), ride(1.5);
        CHECK(std::fabs(aimed + 18) < 0.1f && std::fabs(level - 30 * builtIn.level) < 0.5f && std::fabs(turned()) < 0.05f,
              "he aims 18 degrees to the left from the bike: the view looks where the game's does, with its own horizon, and is on the nose again after");
        b.lean = 0, ride(1);
        // a wheelie
        b.nose = 50, ride(2.5);
        CHECK(std::fabs(up() - 50 * builtIn.pitch) < 2.f && std::fabs(turned()) < 0.05f, with("a wheelie to 50 degrees: the view goes up %.1f degrees", double(up())));
        b.nose = 0, ride(2);
        // what the mod says: its numbers, a view fixed to the bike, none of it
        char said[400];
        snprintf(said, sizeof(said), "%.*s,\"rlevel\":1,\"rpitch\":1,\"rcalm\":0}", int(strlen(bike)) - 1, bike);
        neck(said), b.lean = 30, b.nose = 20, ride(2);
        CHECK(std::fabs(horizon() - std::asin(std::sin(30 * rad) * std::cos(20 * rad)) / rad) < 0.3f && std::fabs(up() - 20) < 0.5f &&
                  neckfx::dot(camPose().up.vec(), carPose().up.vec()) > 0.9999f,
              with("all of the lean and all of the nose said by the mod (bike_neck_tune): the view goes with the bike (%.1f and %.1f degrees)", double(horizon()), double(up())));
        snprintf(said, sizeof(said), "%.*s,\"rlevel\":9,\"rfirm\":-1,\"rreach\":7}", int(strlen(bike)) - 1, bike);
        neck(said), ride(1);
        CHECK(sound(camPose()) && std::fabs(horizon() - std::asin(std::sin(30 * rad) * std::cos(20 * rad)) / rad) < 3.f, "numbers out of their range: brought into it");
        b.nose = 0, neck(bike), ride(2);
        snprintf(said, sizeof(said), "%.*s,\"view\":1}", int(strlen(bike)) - 1, bike);
        neck(said), ride(1);
        CHECK(std::fabs(horizon() - 30) < 0.5f, "the hood's view with rider said: fixed to the bike, as a fixed view is");
        neck(bike), ride(1);
        snprintf(said, sizeof(said), "%.*s,\"rider\":0}", int(strlen(bike)) - 1, bike);
        // (JSON's later "rider" isn't read: the first is. So it is said without the first.)
        neck("{\"in\":1,\"look\":1,\"slide\":0,\"track\":0,\"steer\":0,\"inertia\":1,\"qswing\":0,\"rider\":0}");
        ride(1);
        CHECK(std::fabs(horizon() - 30) < 0.5f && !g_rider.known(), "rider 0 said: the game's own view, and nothing kept");
        // a break, and the bike put somewhere else
        neck(bike), ride(2);
        d.ms += 5000, d.x -= 900;
        frame();
        CHECK(std::fabs(horizon() - 30 * builtIn.level) < 0.3f && std::fabs(turned()) < 0.05f && sound(camPose()),
              "after a break, 900 m away: the view is there from its first frame, with no way to go");
        b.lean = 0, ride(1);
        // given back in a lean: the game shows first person for a few frames yet, and its own horizon goes with the bike
        b.lean = 30, neck(bike), ride(2);
        const float kept = horizon();
        g_viewStuck = true;
        neck("{\"in\":0,\"look\":0}");
        float most = 0;
        for (int i = 0; i < 5; i++) tick(), frame(), most = std::max(most, std::fabs(horizon() - kept));
        CHECK(viewRequest() == kThird && std::fabs(kept - 30 * builtIn.level) < 0.5f && most < 0.1f,
              with("the view given back in a lean of 30 degrees: the horizon stays level (%.1f degrees, at most %.2f off that) until the game has changed over", double(kept), double(most)));
        g_viewStuck = false, tick();
        CHECK(viewMode() == kThird && g_neckCar.load() == g_vehicle, "(the game changes on this tick)");
        tick();
        CHECK(!g_neckCar.load(), "and then the view is let go of");
        neck(bike), tick(), tick(), b.lean = 0, ride(1);
        g_logged[0] = 0;  // (what he is told of the whole stay is tested further down)
        for (int i = 0; i < 240; i++) b.lean = 20 * std::sin(i * 0.05), b.side = 0.25 * std::sin(i * 0.126), frame();  // (for the log)
        b.lean = b.side = 0, ride(1);
        sayHello();
        CHECK(has(g_helloJson, "\"rider\":true") && g_helloJson[strlen(g_helloJson) - 1] == '}', "the hello says the plugin has it, and is whole");
        neck("{\"in\":1,\"look\":1}");
        run(1, 14, 0, 0);
    }

    // not the camera, not a car: left alone
    d.frame(14, 40, -40);
    pointer(g_cam, kLookVtable);
    before = camPose();
    finalize();
    CHECK(same(before, camPose()) && passedOn(), "another kind of camera: untouched");
    pointer(g_cam, kFirstPersonVtable);
    d.frame(14, 40, -40);
    const float nan = NAN;
    memcpy(g_vehicle + 0x44, &nan, 4);
    before = camPose();
    finalize();
    CHECK(same(before, camPose()) && passedOn(), "a car that isn't one: untouched");
    run(1, 14, 0, 0);

    // left again: out of the car, switched off, the mod gone
    tick(false);
    CHECK(g_neckCar.load() == nullptr && viewRequest() == kThird, "out of the car: third person asked for");
    d.frame(14, 40, -40);
    before = camPose();
    finalize();
    CHECK(same(before, camPose()) && passedOn(), "and the camera is the game's own from the next frame");
    tick(false);
    CHECK(viewMode() == kThird && viewRequest() == kNoRequest && !g_viewOurs, "then the view's own no request is back");
    CHECK(has(g_logged, "given back"), "with a line in the log");
    CHECK(has(g_logged, "the in-car view's head (view 0, inertia 0 %, smoothing 100 %): it looked up to ") && has(g_logged, " by inertia, leaned ") &&
          has(g_logged, "The car's nose turned unevenly by ") && has(g_logged, " G across, ") && has(g_logged, "degrees off the nose while he didn't look round"),
          "and two more that say how the head went: how far each part of it, how evenly, and what the car and the game's own view did");
    CHECK(has(g_logged, "the rider's view on the bike, ") && has(g_logged, "the horizon took 30 % of that at up to ") &&
              has(g_logged, "the game's own view under it: its horizon took 100 % of the bike's lean") && has(g_logged, "the rider's head was -0.25 to 0.25 m to the right of the bike's middle") &&
              has(g_logged, "how unevenly it went, in degrees a frame: the nose's heading "),
          "and three for the rider's view on a bike: what it did, and what the game's own view did under it");
#ifdef SHOW_NECK_LOG  // (to read the lines as his log will have them)
    for (const char* at = strstr(g_logged, "the in-car view's"); at; at = strstr(at + 1, "the in-car view's"))
        printf("     %.*s\n", int(strcspn(at, "\n")), at);
    for (const char* at = strstr(g_logged, "the rider's view on the bike"); at; at = nullptr) printf("     %s", at);
#endif
    g_writes = 0;
    setI32(g_view, kViewRequest, kFirstPerson);  // some other mod's
    tick(false);
    CHECK(g_writes == 0 && viewRequest() == kFirstPerson, "someone else's request is left alone after that");
    setI32(g_view, kViewRequest, kNoRequest), setI32(g_view, kViewMode, kThird);
    neck("{\"in\":1,\"look\":1}");
    tick(), tick();
    CHECK(viewMode() == kFirstPerson, "in again");
    g_testNow += 1001;
    tick(), tick(), tick();
    CHECK(viewMode() == kThird && viewRequest() == kNoRequest, "the mod silent for a second: given back");
    neck("{\"in\":1,\"look\":1}");
    tick(), tick();
    neck("{\"in\":0,\"look\":0}");
    tick(), tick();
    CHECK(viewMode() == kThird && viewRequest() == kNoRequest, "switched off: given back at once");
    CHECK(has(g_viewJson, "\"first\":false,\"back\":true"), "and the mod is told the game is in third person again");
    g_viewStuck = true;
    setI32(g_view, kViewMode, kFirstPerson);
    neck("{\"in\":1,\"look\":1}");
    tick();
    neck("{\"in\":0,\"look\":0}");
    for (int i = 0; i < 200; i++) tick();
    CHECK(viewRequest() == kNoRequest && !g_viewOurs, "a view that won't go back isn't held on to for ever");
    CHECK(has(g_viewJson, "\"first\":true,\"back\":true") && has(g_logged, "stayed in first person"),
          "and that is said, to the mod and in the log");
    g_viewStuck = false;
    setI32(g_view, kViewMode, kThird);
    g_noView = true;
    neck("{\"in\":1,\"look\":1}");
    g_testNow += 300;
    tick();
    CHECK(has(g_viewJson, "\"ok\":false") && has(g_viewJson, "can't be found"), "no view to ask (loading): the mod is told");
    g_noView = false;
    g_testNow += 300;
    neck("{\"in\":1,\"look\":1}");
    tick(), tick();
    CHECK(has(g_viewJson, "\"first\":true"), "and it works once it's there");

    // something else that switches the view: no fight with it
    {
        const auto count = [&](const char* what) {
            int n = 0;
            for (const char* p = g_logged; (p = strstr(p, what)); p++) n++;
            return n;
        };
        const int said = count("the game is in first person");
        for (int i = 0; i < 3; i++) setI32(g_view, kViewMode, kThird), tick(), tick();
        CHECK(viewMode() == kFirstPerson && g_neckCar.load() == g_vehicle, "thrown out of first person three times: asked for again");
        CHECK(count("the game is in first person") == said, "without a line in the log each time");
        setI32(g_view, kViewMode, kThird), tick(), tick();
        CHECK(has(g_logged, "stands back") && g_neckCar.load() == nullptr, "the fourth time in three seconds: the in-car view stands back");
        g_viewJson[0] = 0;
        for (int i = 0; i < 40; i++) g_testNow += 200, neck("{\"in\":1,\"look\":1}"), tick();
        CHECK(viewMode() == kThird && viewRequest() == kNoRequest && !g_viewOurs, "the view is the game's own, in third person");
        CHECK(has(g_viewJson, "\"ok\":false") && has(g_viewJson, "something else keeps switching the view"), "the mod is told why");
        neck("{\"in\":0,\"look\":0}");
        tick(), tick();
        neck("{\"in\":1,\"look\":1}");
        tick(), tick(), tick();
        CHECK(viewMode() == kFirstPerson && has(g_viewJson, "\"first\":true"), "asked for anew: it works again");
    }

    // the view straight ahead when the in-car view starts, though the game's own view comes up looking elsewhere
    {
        g_neckCar.store(nullptr);
        finalize();  // (out of the car: the next start is a new one)
        g_neckCar.store(g_vehicle);
        const auto gameLooks = [&](double degrees) {  // the game's own view, DEGREES to the right of the nose
            Drive v = d;
            v.head += degrees / 57.29577951;
            v.camera();
        };
        neck("{\"in\":1,\"look\":1}");
        d.frame(0, 0, 0), gameLooks(70), finalize();
        CHECK(std::fabs(turned()) < 0.1f, "the in-car view starts straight ahead with the game's view 70 degrees off");
        CHECK(sound(camPose()), "its axes still square");
        for (int i = 0; i < 30; i++) d.frame(0, 0, 0), gameLooks(70 - i * 2), finalize();
        CHECK(std::fabs(turned()) < 0.1f, "and stays there while the game's own view comes round");
        for (int i = 0; i < 40; i++) d.frame(0, 0, 0), gameLooks(1), finalize();
        CHECK(std::fabs(turned() - 1) < 0.1f, "the game's view within 2 degrees of the nose: it is the game's again");
        d.frame(0, 0, 0), gameLooks(50), finalize();
        CHECK(std::fabs(turned() - 50) < 0.1f, "and a look away later is left alone");
        d.frame(0, 0, 0);
        Pose still = camPose();
        finalize();
        CHECK(same(still, camPose()), "nothing written with nothing to turn");
    }

    // The glide between views (ViceFlight.h): what this script says to it as it changes the view. The glide itself is
    // tested where it is (plugin/flight/test, plugin/test/glide_test.cpp).
    {
        neck("{\"in\":0,\"look\":0}");
        tick(), tick(), tick();
        CHECK(viewMode() == kThird && viewRequest() == kNoRequest && !g_viewOurs, "(third person, the view the game's own)");
        // no way in (the glide is off, say): the game is asked at once, as it always was, and its cut may be glided over
        g_glide = GlideSaid();
        neck("{\"in\":1,\"look\":1}");
        tick();
        CHECK(g_glide.leads == 1 && g_glide.vehicle == g_vehicle && g_glide.askeds == 1 && viewMode() == kFirstPerson,
              "the in-car view wanted, and no way in: the game is asked on the same tick");
        CHECK(g_glide.allows == 1 && g_glide.shape == VICE_GLIDE_ARRIVE && g_glide.ms == 300, "and its cut into first person may be glided over");
        for (int i = 0; i < 30; i++) neck("{\"in\":1,\"look\":1}"), tick();
        CHECK(g_glide.allows == 1 && g_glide.leads == 1, "in first person: nothing more is said");
        neck("{\"in\":0,\"look\":0}");
        tick();
        CHECK(g_glide.allows == 2 && g_glide.shape == VICE_GLIDE_LEAVE && viewMode() == kThird, "given back: the cut back out may be glided over");
        tick(), tick();
        CHECK(g_glide.allows == 2 && !g_viewOurs, "(and that is all)");

        // a way in: the picture is on its way to his eyes, and the game isn't asked before the glide says so
        g_glide = GlideSaid(), g_glide.lead = true;
        g_writes = 0;
        for (int i = 0; i < 8; i++) neck("{\"in\":1,\"look\":1}"), tick();
        CHECK(g_glide.leads == 1 && g_writes == 0 && viewMode() == kThird && viewRequest() == kNoRequest && !g_viewOurs && g_glide.allows == 0,
              "a way in: for now the game isn't asked, and nothing is written");
        CHECK(g_neckCar.load() == g_vehicle && has(g_viewJson, "\"ok\":true,\"first\":false"), "the car is known meanwhile, and the mod hears it isn't first person yet");
        g_glide.asks = true;
        neck("{\"in\":1,\"look\":1}"), tick();
        CHECK(viewMode() == kFirstPerson && g_glide.askeds == 1 && g_glide.allows == 1 && g_glide.shape == VICE_GLIDE_ARRIVE && g_viewOurs,
              "the glide's word: the game is asked, and its cut may be glided over");
        neck("{\"in\":1,\"look\":1}"), tick();
        CHECK(has(g_viewJson, "\"first\":true") && g_glide.offs == 0, "and first person is there");
        neck("{\"in\":0,\"look\":0}");
        tick(), tick(), tick();

        // not wanted after all, on the way in: called off, and the game was never asked
        g_glide = GlideSaid(), g_glide.lead = true;
        g_writes = 0;
        neck("{\"in\":1,\"look\":1}"), tick(), tick();
        neck("{\"in\":0,\"look\":0}"), tick();
        CHECK(g_glide.offs == 1 && g_writes == 0 && viewRequest() == kNoRequest && !g_viewOurs && g_glide.allows == 0,
              "not wanted after all on the way in: called off, the game never asked");
        tick(), tick();
        CHECK(g_glide.offs == 1, "(called off once)");
        // the game never answers the way in's word: asked all the same when the glide's time is up (its answer then)
        g_glide = GlideSaid(), g_glide.lead = true;
        neck("{\"in\":1,\"look\":1}"), tick();
        g_glide.asks = true;  // (ViceFlight.cpp says yes after kLeadMostMs at the latest)
        tick(), tick();
        CHECK(viewMode() == kFirstPerson, "the glide's time up: asked");
        neck("{\"in\":0,\"look\":0}");
        tick(), tick(), tick();

        // in first person already (the game's own button): no way in
        g_glide = GlideSaid(), g_glide.lead = true;
        setI32(g_view, kViewMode, kFirstPerson);
        neck("{\"in\":1,\"look\":1}"), tick();
        CHECK(g_glide.leads == 0 && g_glide.allows == 0 && viewRequest() == kFirstPerson, "the game in first person already: no way in, nothing to glide over");
        neck("{\"in\":0,\"look\":0}");
        tick(), tick(), tick();

        // the hood's view from third person: its camera isn't where his head is, so no way in; the cut is glided over
        g_glide = GlideSaid(), g_glide.lead = true;
        neck("{\"in\":1,\"look\":1,\"view\":1}"), tick();
        CHECK(g_glide.leads == 0 && viewMode() == kFirstPerson && g_glide.allows == 1 && g_glide.shape == VICE_GLIDE_ARRIVE,
              "the hood's view from third person: no way in, asked at once");
        tick();
        // another of the in-car views picked while one shows
        neck("{\"in\":1,\"look\":1,\"view\":2}");
        CHECK(g_glide.allows == 2 && g_glide.shape == VICE_GLIDE_EVEN && g_glide.ms == 400, "the bumper's view picked from the hood's: that cut may be glided over");
        neck("{\"in\":1,\"look\":1,\"view\":2}"), tick();
        CHECK(g_glide.allows == 2, "the same view said again: nothing");
        neck("{\"in\":1,\"look\":1}"), tick();
        CHECK(g_glide.allows == 3 && g_optView.load() == 0, "and back to the seat");
        // given back from the hood: its camera isn't in his head, so the picture needn't be out of there in one frame
        neck("{\"in\":1,\"look\":1,\"view\":1}"), tick();
        neck("{\"in\":0,\"look\":0}"), tick();
        CHECK(g_glide.allows == 5 && g_glide.shape == VICE_GLIDE_EVEN && g_glide.ms == 300 && viewMode() == kThird, "given back from the hood: glided over, off gently");
        tick(), tick();
        // (and it stays on the hood for the few frames the game shows first person yet, and no longer than 0.4 s)
        {
            const auto ahead = [&] {  // the camera from where the game has it, along the car
                d.frame(14, 0, 0);
                const Pose bare = camPose();
                finalize();
                const Pose is = camPose();
                return neckfx::dot({is.at.x - bare.at.x + 32.f * (is.at.sx - bare.at.sx), is.at.y - bare.at.y + 32.f * (is.at.sy - bare.at.sy),
                                    is.at.z - bare.at.z}, carPose().forward.vec());
            };
            neck("{\"in\":1,\"look\":1,\"view\":1}"), tick();
            const float hood = ahead();
            g_viewStuck = true;
            neck("{\"in\":0,\"look\":0}");
            float off = 0;
            for (int i = 0; i < 5; i++) tick(), off = std::max(off, std::fabs(ahead() - hood));
            CHECK(viewRequest() == kThird && std::fabs(hood - kHoodAhead) < 0.03f && off < 0.03f,
                  "given back from the hood, the game still in first person for five frames: the camera stays on the hood");
            g_testNow += 400, tick();
            CHECK(!g_neckCar.load() && std::fabs(ahead()) < 1e-3f, "but no longer than 0.4 s");
            g_viewStuck = false, tick(), tick();
            CHECK(viewMode() == kThird && !g_viewOurs, "(given back)");
        }
        neck("{\"in\":1,\"look\":1}"), tick();
        neck("{\"in\":0,\"look\":0}");
        tick(), tick(), tick();
        const int said = g_glide.allows;
        neck("{\"in\":0,\"look\":0,\"view\":1}");
        CHECK(g_glide.allows == said + 0, "a view picked while none shows: nothing to glide over");
        neck("{\"in\":0,\"look\":0}");
        // how long a glide takes is the mod's word
        onSmooth("viceunleashed:smooth", "{\"s\":0.45}", nullptr);
        CHECK(std::fabs(g_glide.seconds - 0.45f) < 1e-6f, "the mod's word on how long a glide takes is passed on");
        CHECK(g_airWallsSaid == 0, "(a mod from before the air camera kept out of the world doesn't ask for that)");
        onSmooth("viceunleashed:smooth", "{\"s\":0.45,\"walls\":1}", nullptr);
        CHECK(g_airWallsSaid == 1, "and whether the air camera keeps out of the world is passed on with it");
        CHECK(std::isnan(g_airSaid.skin) && std::isnan(g_airSaid.in) && g_airSaid.kinds == 0 && g_chaseTune.plain(),
              "with no numbers for it: every camera's are as built");
        onSmooth("viceunleashed:smooth", "{\"s\":0.45,\"walls\":1,\"askin\":1.5,\"athin\":2,\"skin\":0.8,\"tin\":0.02,\"kinds\":4294967039}", nullptr);
        CHECK(g_airSaid.skin == 1.5f && g_airSaid.thin == 2 && g_airSaid.in == 0.02f && std::isnan(g_airSaid.out) && g_airSaid.kinds == 4294967039.0,
              "numbers the mod says for the air camera at walls are passed on with it");
        CHECK(g_chaseTune.sizes().skin == 0.8f && g_chaseTune.sizes().clear == kChaseRoom.clear && g_chaseTune.pace().in == 0.02f &&
              g_chaseTune.pace().out == roomfx::kOut && g_chaseTune.kinds() == ~0x100 && has(g_logged, "the drift camera at walls, as the mod says now: 0.80 m off"),
              "and the drift camera's own are taken, the rest as built, and the log says so");
        g_logged[0] = 0;
        onSmooth("viceunleashed:smooth", "{\"s\":0.45,\"walls\":1,\"askin\":1.5,\"athin\":2,\"skin\":0.8,\"tin\":0.02,\"kinds\":4294967039}", nullptr);
        CHECK(!g_logged[0], "said again (every two seconds): nothing more in the log");
        onSmooth("viceunleashed:smooth", "{\"s\":0.45,\"walls\":1,\"skin\":99,\"clear\":-3,\"tout\":\"x\"}", nullptr);
        CHECK(g_chaseTune.sizes().skin == 2 && g_chaseTune.sizes().clear == 0 && g_chaseTune.pace().out == roomfx::kOut && g_chaseTune.kinds() == -1,
              "numbers that make no sense are held to what does; what is no number is as built");
        onSmooth("viceunleashed:smooth", "{\"s\":0.45,\"walls\":1}", nullptr);
        CHECK(g_chaseTune.plain() && has(g_logged, "as built again"), "no numbers any more: as built again");
        // how far ahead each looks
        CHECK(g_chaseTune.sizes().lead == 0.12f && std::isnan(g_airSaid.lead), "as built the drift camera looks 0.12 s ahead, and nothing is said of it for the air camera");
        onSmooth("viceunleashed:smooth", "{\"s\":0.45,\"walls\":1,\"lead\":0.25,\"alead\":0}", nullptr);
        CHECK(g_chaseTune.sizes().lead == 0.25f && g_airSaid.lead == 0 && std::isnan(g_airSaid.skin) && has(g_logged, "looking 0.25 s ahead"),
              "how far ahead each looks is the mod's word too, each camera's own");
        onSmooth("viceunleashed:smooth", "{\"s\":0.45,\"walls\":1,\"lead\":3}", nullptr);
        CHECK(g_chaseTune.sizes().lead == 0.4f, "no further than 0.4 s");
        onSmooth("viceunleashed:smooth", "{\"s\":0.45,\"walls\":1}", nullptr);
        CHECK(g_chaseTune.plain(), "and as built again");
        // the look behind where the game turns the view: how long there, and how long back
        onSmooth("viceunleashed:smooth", "{\"s\":0.55,\"walls\":1,\"behind\":0.9625,\"ahead\":0.818}", nullptr);
        CHECK(g_r3Said.behind == 0.9625f && g_r3Said.ahead == 0.818f, "how long a look behind takes, and the way back, is handed on to the glide");
        onSmooth("viceunleashed:smooth", "{\"s\":0.45,\"walls\":1}", nullptr);
        CHECK(g_r3Said.behind == 0 && g_r3Said.ahead == 0, "not said (an older main.lua): the glide goes by its own");
        onSmooth("viceunleashed:smooth", "{}", nullptr);
        CHECK(g_glide.seconds == 0 && g_airWallsSaid == 0, "none: off");
        g_glide = GlideSaid();
        // (as the tests below have it: in the car, in first person)
        neck("{\"in\":1,\"look\":1}");
        tick(), tick();
        CHECK(viewMode() == kFirstPerson, "(in again)");
    }

    // The in-car view's reads (his word, Dec 23, 3:08 AM: "it also has to be done for the neck effects once it's
    // figured out and fixed for Chase Cam"): seven guarded reads on every frame before.
    {
        g_cam[kLookedAt + 4] = 0;
        const auto both = [&](int frames) {  // the script's tick and the camera's frame, as the game runs them
            for (int i = 0; i < frames; i++) neck("{\"in\":1,\"look\":1}"), tick(), d.frame(14, 30, -30), finalize();
        };
        both(260);  // (every place has asked, and asked again)
        CHECK(g_neckCar.load() == g_vehicle && viewMode() == kFirstPerson && std::fabs(turned()) > 3, "(the in-car view is on, the head turned)");
        g_asks = 0;
        both(60);
        CHECK(g_asks <= 9, "a second of the in-car view, the long way: each place asks at most once");
        // the script thread held (the pause menu): nobody says the car is still there
        g_asks = 0;
        g_testNow += kVouchMs + 1;
        int asked = 0;
        for (int i = 0; i < 8; i++) {
            const int before = g_asks;
            d.frame(14, 30, -30), finalize();
            asked += g_asks > before;
        }
        CHECK(asked == 8, "the script thread silent: the car is asked about on every frame of the camera, as before");
        both(3);
        // Windows' quick answer
        pPages = fakePages, g_quick = QUICK_YES;
        both(130);  // (the long way's answers run out)
        g_asks = 0, g_quickCalls = 0;
        const float was = turned();
        both(600);
        CHECK(g_asks == 0 && g_quickCalls >= 600 * 5, "ten seconds of the in-car view with it: ViceHook not asked once");
        CHECK(viewMode() == kFirstPerson && std::fabs(turned() - was) < 1.f && std::fabs(turned()) > 3, "and the head as it was");
        pPages = nullptr;
    }
    // a reload: everything as the game had it
    onUnload();
    gameView();
    CHECK(untouched() && !g_neckIn && viewMode() == kThird && g_neckCar.load() == nullptr, "unload: the call as the game has it, third person");
    finalize();
    CHECK(passedOn(), "and it goes straight to the game's function");
    CHECK(tryNeckHook() == nullptr, "hooked again after a reload");
    const int32_t later = 0x4321;
    memcpy(call + 1, &later, 4);  // another mod took it after us
    unhookNeck();
    CHECK(memcmp(call + 1, &later, 4) == 0, "someone else's call is left as it is");
    (void)edges;
}

// ---- the one camera: the game's third-person camera placed on every frame drawn

static uint8_t g_fcam[0x100];      // the game's follow camera (the pose at +0x20)
static uint8_t g_director[0x300];  // the gameplay director: the camera that shows at +0x238
static uint8_t g_frame[0x80];      // what the lens is stored in (+0x50)
static const double kRad = 57.29577951;

// The game's own place for its follow camera: BACK metres behind the nose turned ROUND degrees, UP metres up, level.
static void gameFollow(const Drive& d, double back = 6.5, double up = 1.9, double round = 0) {
    Pose p{};
    const double h = d.head + round / kRad;
    const float s = float(std::sin(h)), c = float(std::cos(h));
    p.right = {c, -s, 0, 0.25f}, p.forward = {s, c, 0, 0.5f}, p.up = {0, 0, 1, 0.75f};
    const double px = d.x - back * s, py = d.y - back * c;
    const int sx = int(std::floor(px / 32)), sy = int(std::floor(py / 32));
    p.at = {float(px - 32.0 * sx), float(py - 32.0 * sy), float(d.z + up), int16_t(sx), int16_t(sy)};
    memcpy(g_fcam + 0x20, &p, sizeof(p));
}
static Pose followPose() {
    Pose p;
    memcpy(&p, g_fcam + 0x20, sizeof(p));
    return p;
}
static neckfx::Vec fromCar() { return between(carPose().at, followPose().at); }  // the camera from the car, metres
static void chase(const char* json) { onChase("viceunleashed:chase", json, nullptr); }
// the mod's word: the view's yaw in the mod's own measure (the world's x axis is 0, counter-clockwise), radians
static void chaseYaw(double yaw, double rate = 0, const char* more = "") {
    char json[256];
    snprintf(json, sizeof(json), "{\"on\":1,\"yaw\":%.9g,\"rate\":%.9g,\"dist\":5.5,\"height\":1.6,\"aim\":0.7,\"gx\":0,\"gy\":0,"
             "\"fov\":62%s}", yaw, rate, more);
    chase(json);
}
static double noseYaw(const Drive& d) { return 1.5707963267948966 - d.head; }  // the nose, in the mod's measure
static void finalizeAt(uintptr_t site) {
    memset(&g_seen, 0, sizeof(g_seen));
    go(&g_regs, g_image + site);
}
static bool passedOnAt(uintptr_t site) {
    return memcmp(&g_seen, &g_regs, offsetof(Regs, rsp)) == 0 && memcmp(g_seen.xmm, g_regs.xmm, sizeof(g_regs.xmm)) == 0 &&
           g_seen.rsp == g_goRsp - 8 && g_seen.back == reinterpret_cast<uint64_t>(g_image + site + 5) && (g_seen.flags & 1);
}
static float lensOf(float fov) {  // the game stores a field of view: what ends up in the frame
    Regs r = g_regs;
    r.rcx = reinterpret_cast<uint64_t>(g_frame);
    memcpy(r.xmm[0], &fov, 4);
    memset(g_frame, 0, sizeof(g_frame));
    go(&r, g_image + kLensStore);
    float got;
    memcpy(&got, g_frame + 0x50, 4);
    return got;
}

// ---- the world for the camera that keeps out of it: boxes along the axes, ViceHook's raycast over them, and the two
// natives that say what an entity is (500: a vehicle, 600: a person, anything else: a thing)
struct Solid {
    float lo[3], hi[3];
    Ent who;
    bool there;
    bool plant = false;  // met only by a ray that asks for the game's bit 256 as well
};
static std::vector<Solid> g_solids;
static int g_rays, g_rayAnswer = 1;  // rays so far; -1: the game doesn't run them
static int g_rayKinds, g_raysOfAll, g_raysOfSome;  // the kinds the last ray asked for; rays that asked for all, for fewer
static Ent g_rayIgnored;
static int fakeRaycast(const Vector3* from, const Vector3* to, int flags, Ent ignore, int options, RayHit* hit) {
    g_rays++, g_rayIgnored = ignore, g_rayKinds = flags;
    (flags == -1 ? g_raysOfAll : g_raysOfSome)++;
    if (g_rayAnswer < 0 || options != 4) return -1;
    const float f[3] = {from->x, from->y, from->z}, v[3] = {to->x - from->x, to->y - from->y, to->z - from->z};
    float nearest = 2;
    const Solid* met = nullptr;
    for (const Solid& b : g_solids) {
        if (!b.there || (b.plant && !(flags & 0x100))) continue;
        float t0 = 0, t1 = 1;
        bool inside = true, miss = false;
        for (int i = 0; i < 3; i++) {
            if (f[i] < b.lo[i] || f[i] > b.hi[i]) inside = false;
            if (std::fabs(v[i]) < 1e-9f) {
                if (f[i] < b.lo[i] || f[i] > b.hi[i]) miss = true;
                continue;
            }
            float x = (b.lo[i] - f[i]) / v[i], y = (b.hi[i] - f[i]) / v[i];
            if (x > y) std::swap(x, y);
            t0 = std::max(t0, x), t1 = std::min(t1, y);
        }
        if (inside || miss || t0 > t1 || t0 >= nearest) continue;
        nearest = t0, met = &b;
    }
    if (!met) return 0;
    hit->pos = {f[0] + v[0] * nearest, f[1] + v[1] * nearest, f[2] + v[2] * nearest, 0};
    hit->entity = met->who;
    return 1;
}
static uint64_t g_nativeId, g_nativeArgs[8], g_nativeOut[4];
static int g_nativeArgc, g_nativeCalls;
static void fakeInit(uint64_t id) { g_nativeId = id, g_nativeArgc = 0; }
static void fakePush(uint64_t v) {
    if (g_nativeArgc < 8) g_nativeArgs[g_nativeArgc++] = v;
}
static uint64_t* fakeCall() {
    g_nativeCalls++;
    g_nativeOut[0] = 0xAAAAAAAA00000000ull;  // (a BOOL is the low half; the rest is what was there)
    if (g_nativeId == 0xA03313B33C26950Bull && g_nativeArgs[0] == 500) g_nativeOut[0] |= 1;
    if (g_nativeId == 0xD225B15A307E896Eull && g_nativeArgs[0] == 600) g_nativeOut[0] |= 1;
    return g_nativeOut;
}

static void chaseTests() {
    if (g_image == MAP_FAILED) return;
    const Ent car{77, 0};
    // five bytes changed while the game may run them: every place in an 8-byte cell
    {
        alignas(8) uint8_t code[24];
        const uint8_t have[5] = {0xE8, 1, 2, 3, 4}, want[5] = {0xE9, 9, 8, 7, 6}, other[5] = {0xE8, 1, 2, 3, 5};
        bool good = true;
        for (size_t off = 0; off < 7; off++) {
            for (size_t i = 0; i < sizeof(code); i++) code[i] = uint8_t(0xA0 + i);
            uint8_t clean[24];
            memcpy(code + off, have, 5), memcpy(clean, code, 24);
            good = good && !swapFive(code + off, other, want) && memcmp(code, clean, 24) == 0;
            good = good && swapFive(code + off, have, want) && memcmp(code + off, want, 5) == 0;
            memcpy(code + off, have, 5);
            good = good && memcmp(code, clean, 24) == 0;  // (nothing round the five bytes was touched)
        }
        CHECK(good, "five bytes are changed at any place in a cell, only where they are as expected, nothing round them");
        memcpy(code + 7, have, 5);
        CHECK(!swapFive(code + 7, have, want) && memcmp(code + 7, have, 5) == 0, "(the one place it can't: left as it is)");
    }
    uint8_t* const a = g_image + kFollowCallA;
    uint8_t* const b = g_image + kFollowCallB;
    uint8_t* const lens = g_image + kLensStore;
    memcpy(a, kFollowBytesA, 5), memcpy(b, kFollowBytesB, 5), memcpy(lens, kLensBytes, 5);
    farJump(a + 5, reinterpret_cast<void*>(&goBack)), farJump(b + 5, reinterpret_cast<void*>(&goBack));
    farJump(lens + 5, reinterpret_cast<void*>(&goBack));
    farJump(g_image + kFinalize, reinterpret_cast<void*>(&seenByGame));
    absJump(g_image + kViewState, reinterpret_cast<void*>(&fakeViewState));
    CHECK(i32(a, 1) + int64_t(kFollowCallA) + 5 == int64_t(kFinalize) && i32(b, 1) + int64_t(kFollowCallB) + 5 == int64_t(kFinalize),
          "(both calls go to the function that finishes a camera, as the game has them)");
    put(kDirector, reinterpret_cast<uint64_t>(g_director));
    const auto shows = [](uint8_t* cam) {
        const auto p = reinterpret_cast<uint64_t>(cam);
        memcpy(g_director + kDirectorActive, &p, 8);
    };
    shows(g_fcam);
    setI32(g_view, kViewMode, kThird), setI32(g_view, kViewRequest, kNoRequest);
    g_regs.rsi = reinterpret_cast<uint64_t>(g_fcam);
    uint8_t cleanA[16], cleanB[16], cleanL[16], now[16];
    memcpy(cleanA, a - 3, 16), memcpy(cleanB, b - 3, 16), memcpy(cleanL, lens - 3, 16);
    const auto untouched = [&] {
        return memcmp(cleanA, a - 3, 16) == 0 && memcmp(cleanB, b - 3, 16) == 0 && memcmp(cleanL, lens - 3, 16) == 0;
    };
    Drive d;
    d.x = 100, d.y = 200;
    const auto tick = [&](bool driving = true) { g_testNow += 16, chaseTick(car, driving, g_testNow); };
    // one frame of the game: the car moves, the game works out its own follow camera, the mod may speak, and the
    // camera is finished through the first call
    const auto frame = [&](double v = 0, double slide = 0, double turn = 0) {
        d.frame(v, slide, turn);
        gameFollow(d);
        tick();
        finalizeAt(kFollowCallA);
    };
    g_chasedSaid = 0;
    for (int i = 0; i < 40; i++) frame(10);
    Pose game = followPose();
    gameFollow(d);
    CHECK(untouched() && !g_chaseIn && !g_chasedSaid && same(game, followPose()),
          "not asked for: the game's code and camera untouched, nothing said");
    sayHello();
    CHECK(has(g_helloJson, "\"chase\":true"), "the plugin's hello says it has the one camera");
    CHECK(has(g_helloJson, "\"smooth\":true"), "and the glide between views");

    // what keeps the hooks out
    g_stamp = 123, g_buildName = "Xbox Series 1.0.3.0";
    chaseYaw(noseYaw(d));
    tick();
    CHECK(untouched() && has(g_chasedJson, "\"ok\":false") && has(g_chasedJson, "isn't 1.0.2.1"),
          "another game build: nothing changed, and the mod is told why");
    CHECK(!strchr(g_chasedJson, '\\') && strlen(g_chasedJson) < 199, "the reason fits, as plain text inside the JSON");
    g_stamp = 1794606036u, g_buildName = "";
    const auto fresh = [] { return g_chaseWhy = nullptr, hookChase(); };
    b[1] = 0x77;
    CHECK(has(fresh(), "another mod") && b[1] == 0x77 && memcmp(cleanA, a - 3, 16) == 0 && !g_chaseIn,
          "another mod has one of the calls: both left alone");
    memcpy(b, kFollowBytesB, 5);
    a[0] = 0x90;
    CHECK(has(fresh(), "isn't where") && !g_chaseIn, "other code there: not hooked");
    memcpy(a, kFollowBytesA, 5);
    CHECK(hookChase() != nullptr && untouched(), "asked once a load: the answer stays");

    // asked for: both calls go through the thunk, and the lens's store too
    g_chaseWhy = nullptr, g_chasedJson[0] = 0, g_testNow += 600;
    chaseYaw(noseYaw(d));
    tick();
    CHECK(g_chaseIn && g_lensIn && a[0] == 0xE8 && b[0] == 0xE8 && lens[0] == 0xE9, "hooked: still two calls, and a jump at the lens");
    memcpy(now, a - 3, 16);
    CHECK(memcmp(now, cleanA, 4) == 0 && memcmp(now + 8, cleanA + 8, 8) == 0 && memcmp(now + 4, cleanA + 4, 4) != 0,
          "only the 4 bytes of where the first call goes changed");
    memcpy(now, b - 3, 16);
    CHECK(memcmp(now, cleanB, 4) == 0 && memcmp(now + 8, cleanB + 8, 8) == 0, "and of the second");
    memcpy(now, lens - 3, 16);
    CHECK(memcmp(now, cleanL, 3) == 0 && memcmp(now + 8, cleanL + 8, 8) == 0, "and the lens's five bytes");
    CHECK(g_chaseCar.load() == g_vehicle && has(g_chasedJson, "\"ok\":true"), "the player's car is known, the mod is told");
    d.frame(0, 0, 0), gameFollow(d);
    finalizeAt(kFollowCallA);
    CHECK(passedOnAt(kFollowCallA), "the first call: every register, the flags and the stack reach the game's function");
    finalizeAt(kFollowCallB);
    CHECK(passedOnAt(kFollowCallB), "the second call too");

    // eased in from the game's own camera, then exactly where the mod's rule has it
    const auto ours = [&](double yaw, double dist = 5.5, double height = 1.6) {
        const neckfx::Vec c = fromCar();
        return std::fabs(c.x + dist * std::cos(yaw)) < 2e-3 && std::fabs(c.y + dist * std::sin(yaw)) < 2e-3 &&
               std::fabs(c.z - height) < 2e-3;
    };
    const auto looksAtCar = [&](double aim = 0.7) {  // down its forward axis: the car's middle, AIM up
        const Pose p = followPose();
        const neckfx::Vec c = fromCar();
        const neckfx::Vec to = neckfx::unit(neckfx::Vec{-c.x, -c.y, float(aim) - c.z});
        return neckfx::dot(to, p.forward.vec()) > 0.999999f && std::fabs(p.right.z) < 1e-5f && p.up.z > 0.5f && sound(p);
    };
    {
        g_chaser = Chaser();
        g_testNow += 16;
        const double yaw = noseYaw(d) + 40 / kRad;  // the view 40 degrees round from behind the car
        float step = 0, most = 0;
        neckfx::Vec was{};
        bool level = true;
        for (int i = 0; i < 30; i++) {
            chaseYaw(yaw);
            frame(15);
            const neckfx::Vec c = fromCar();
            if (i == 0) {
                const neckfx::Vec g{float(-6.5 * std::sin(d.head)), float(-6.5 * std::cos(d.head)), 1.9f};
                step = std::sqrt(neckfx::dot(c + g * -1.f, c + g * -1.f));
            } else {
                most = std::max(most, std::sqrt(neckfx::dot(c + was * -1.f, c + was * -1.f)));
            }
            was = c;
            level = level && std::fabs(followPose().right.z) < 1e-5f && sound(followPose());
        }
        CHECK(step < 0.1f, "the first frame: hardly off the game's own camera (no cut)");
        CHECK(most < 0.5f && most > 0.05f, "then eased over, no more than half a metre a frame");
        CHECK(level, "level and square all the way");
        CHECK(ours(yaw) && looksAtCar(), "after a third of a second: 5.5 m behind the view's direction, 1.6 m up, looking at the car");
        CHECK(std::fabs(followPose().right.pad - 0.25f) < 1e-6f, "(what else the game keeps in the camera's axes is left)");
    }
    // every frame from the car's place on that frame, the mod's word or not
    {
        const double yaw = noseYaw(d) + 40 / kRad;
        bool good = true;
        for (int i = 0; i < 40; i++) {
            if (i % 3 == 0) chaseYaw(yaw);  // (the mod isn't run on two frames of three)
            frame(30, 10, 25);
            good = good && ours(yaw) && looksAtCar();
        }
        CHECK(good, "at 108 km/h in a bend, the mod run on one frame in three: on the car every frame, to the millimetre");
        // the yaw carried on at its turning speed between the mod's words, for a tenth of a second at most
        const uint32_t at = d.ms;  // (the game's time when the mod's word comes)
        chaseYaw(yaw, 1.0);
        frame(30);
        for (int i = 0; i < 3; i++) frame(30);
        const double carried = double(d.ms - at) / 1000;
        CHECK(ours(yaw + carried) && carried > 0.04, "three frames with no word: the view turned on at its speed");
        for (int i = 0; i < 12; i++) frame(30);
        CHECK(ours(yaw + 0.1), "but no further than a tenth of a second's turn");
        // twice in a frame (both calls for the same camera): the second changes nothing
        chaseYaw(yaw);
        frame(30);
        const Pose once = followPose();
        const uint32_t frames = g_chaseFrames.load();
        finalizeAt(kFollowCallB);
        CHECK(same(once, followPose()) && g_chaseFrames.load() == frames, "the second call in a frame changes nothing");
        // the road's slope, as the mod's cameras had it: the camera rises with the road behind the car
        chaseYaw(yaw, 0, ",\"gx\":0.1,\"gy\":0");
        chase("{\"on\":1,\"yaw\":0,\"rate\":0,\"dist\":5.5,\"height\":1.6,\"aim\":0.7,\"gx\":0.1,\"gy\":0.05,\"fov\":62}");
        frame(30);
        CHECK(std::fabs(fromCar().z - (1.6 - 0.55)) < 2e-3, "a road falling away behind: the camera 0.55 m lower");
        chase("{\"on\":1,\"yaw\":0,\"rate\":0,\"dist\":5.5,\"height\":1.6,\"aim\":0.7,\"gx\":-0.9,\"gy\":0,\"fov\":62}");
        frame(30);
        CHECK(std::fabs(fromCar().z - (1.6 + 0.6 * 5.5)) < 2e-3, "and no steeper than the mod's own limit");
        // across the line between two of the game's 32 m squares
        d.x = 129.0, d.y = 191.0;
        chaseYaw(0.3);
        frame(0);
        const Pose c = followPose(), v = carPose();
        CHECK(ours(0.3) && (c.at.sx != v.at.sx || c.at.sy != v.at.sy) && c.at.x >= 0 && c.at.x < 32 && c.at.y >= 0 && c.at.y < 32,
              "the camera in the next square from the car's: placed right, kept as the game keeps a place");
    }
    // the lens
    {
        chaseYaw(0.3);
        frame(0);
        CHECK(std::fabs(lensOf(50) - 62) < 1e-4f, "the game's field of view of 50 is stored as the mod's 62");
        CHECK(std::fabs(lensOf(0.5f) - 0.5f) < 1e-6f && lensOf(300) == 300, "what is no field of view goes through as it is");
        g_testNow += 200;
        CHECK(lensOf(50) == 50, "not placed for a moment (another camera's frame): the game's own");
        chase("{\"on\":1,\"yaw\":0.3,\"rate\":0,\"dist\":5.5,\"height\":1.6,\"aim\":0.7,\"fov\":0}");
        frame(0);
        CHECK(lensOf(50) == 50, "no field of view asked for: the game's own");
        Regs r = g_regs;
        r.rcx = reinterpret_cast<uint64_t>(g_frame);
        memset(&g_seen, 0, sizeof(g_seen));
        go(&r, g_image + kLensStore);
        CHECK(true, "(the store's thunk comes back)");
    }
    // the mod stops: eased back to the game's own camera, then nothing is written
    {
        chaseYaw(noseYaw(d) + 1.0);
        for (int i = 0; i < 30; i++) chaseYaw(noseYaw(d) + 1.0), frame(20);
        CHECK(ours(noseYaw(d) + 1.0), "(placed)");
        chase("{\"on\":0}");
        frame(20);
        const neckfx::Vec first = fromCar();
        CHECK(std::fabs(first.x + 5.5 * std::cos(noseYaw(d) + 1.0)) < 0.2 && std::fabs(first.z - 1.6) < 0.05,
              "switched off: the first frame hardly off where it was (no cut)");
        const float mid = lensOf(50);
        for (int i = 0; i < 6; i++) frame(20);
        CHECK(mid > 60 && lensOf(50) < mid && lensOf(50) > 50, "the lens eases back with it");
        for (int i = 0; i < 30; i++) frame(20);
        d.frame(20, 0, 0), gameFollow(d);
        game = followPose();
        tick();
        finalizeAt(kFollowCallA);
        CHECK(same(game, followPose()) && lensOf(50) == 50, "after a third of a second: the game's own camera and lens, untouched");
        // the mod's word stays away (the phone, a menu): the same, after 0.4 s of the game's time
        for (int i = 0; i < 30; i++) chaseYaw(noseYaw(d) + 1.0), frame(20);
        CHECK(ours(noseYaw(d) + 1.0), "(placed again)");
        for (int i = 0; i < 20; i++) g_chaseAt.store(g_testNow), frame(20);
        CHECK(ours(noseYaw(d) + 1.0), "a third of a second without a word: still placed");
        for (int i = 0; i < 40; i++) g_chaseAt.store(g_testNow), frame(20);
        d.frame(20, 0, 0), gameFollow(d);
        game = followPose();
        finalizeAt(kFollowCallA);
        CHECK(same(game, followPose()), "no word for longer: back to the game's own camera");
        // the game paused (its clock stands still, the frames go on): the camera stays where it is
        for (int i = 0; i < 30; i++) chaseYaw(0.5), frame(20);
        const Pose held = followPose();
        bool stays = true;
        for (int i = 0; i < 90; i++) {
            put(kGameStep, 0.f);
            gameFollow(d);
            g_testNow += 16;
            finalizeAt(kFollowCallA);
            stays = stays && same(held, followPose());
        }
        CHECK(stays, "paused for a second and a half: the camera stays put");
    }
    // only the camera that shows, only in third person, only while driving
    {
        for (int i = 0; i < 30; i++) chaseYaw(0.5), frame(20);
        static uint8_t cutscene[0x100];
        shows(cutscene);
        chaseYaw(0.5);
        d.frame(20, 0, 0), gameFollow(d);
        game = followPose();
        tick();
        finalizeAt(kFollowCallA);
        CHECK(same(game, followPose()), "another camera shows (a cutscene): the follow camera is left alone");
        for (int i = 0; i < 30; i++) chaseYaw(0.5), frame(20);
        shows(g_fcam);
        chaseYaw(0.5);
        frame(20);
        const neckfx::Vec back = fromCar();
        CHECK(std::fabs(back.x + 6.5 * std::sin(d.head)) < 0.2 && std::fabs(back.y + 6.5 * std::cos(d.head)) < 0.2,
              "it shows again: eased in anew from the game's own place");
        for (int i = 0; i < 30; i++) chaseYaw(0.5), frame(20);
        CHECK(ours(0.5), "(and placed)");
        setI32(g_view, kViewMode, kFirstPerson);
        g_chasedJson[0] = 0;
        for (int i = 0; i < 40; i++) chaseYaw(0.5), frame(20);
        d.frame(20, 0, 0), gameFollow(d);
        game = followPose();
        finalizeAt(kFollowCallA);
        CHECK(same(game, followPose()) && has(g_chasedJson, "\"first\":true"), "the game in first person: left alone, and the mod is told");
        setI32(g_view, kViewMode, kThird);
        for (int i = 0; i < 30; i++) chaseYaw(0.5), frame(20);
        CHECK(ours(0.5), "(third person again: placed)");
        chaseYaw(0.5);
        d.frame(20, 0, 0), gameFollow(d);
        game = followPose();
        g_glide = GlideSaid();
        tick(false);
        finalizeAt(kFollowCallA);
        CHECK(same(game, followPose()) && g_chaseCar.load() == nullptr, "out of the driver's seat: left alone at once");
        CHECK(g_glide.allows == 1 && g_glide.shape == VICE_GLIDE_EVEN && g_glide.ms == 400,
              "and that cut, from the drift camera to the game's own, may be glided over (ViceFlight.h)");
        tick(false), tick(false);
        CHECK(g_glide.allows == 1, "said once");
        // (with the game's own camera up as he gets out there is nothing to glide over)
        tick(), tick();
        CHECK(g_chaseCar.load() == g_vehicle && g_chaseWeight.load() == 0, "(in again, the drift camera not placed yet)");
        tick(false);
        CHECK(g_glide.allows == 1, "out again before the drift camera was up: nothing said");
        // He begins to use a vehicle (the game names it a moment before he is at its wheel): a cut of the game's own
        // camera from there until ours is up may be glided over; said once for each vehicle
        g_glide = GlideSaid();
        usesTick(Ent{}), usesTick(Ent{77, 0});
        CHECK(g_glide.allows == 1 && g_glide.shape == VICE_GLIDE_EVEN && g_glide.ms == kUsesMs,
              "he begins to use a vehicle: what the game's camera does until ours is up may be glided over");
        usesTick(Ent{77, 0}), usesTick(Ent{77, 0});
        CHECK(g_glide.allows == 1, "said once");
        usesTick(Ent{}), usesTick(Ent{});
        CHECK(g_glide.allows == 1, "out of it: nothing (that cut is the drift camera's to say)");
        usesTick(Ent{77, 0});
        CHECK(g_glide.allows == 2, "and into it again: said again");
        usesTick(Ent{});
        // a place that can't be right (the game's own camera 100 m from ours): nothing is written
        for (int i = 0; i < 30; i++) chaseYaw(0.5), frame(20);
        chaseYaw(0.5);
        d.frame(20, 0, 0), gameFollow(d, 100);
        game = followPose();
        tick();
        finalizeAt(kFollowCallA);
        CHECK(same(game, followPose()) && g_chaseFarOff.load() == 1, "100 m from the game's own camera: nothing written");
        // a look behind as it starts: no easing through the car
        g_chaser = Chaser();
        chaseYaw(noseYaw(d) + 3.14159265);
        frame(20);
        CHECK(ours(noseYaw(d) + 3.14159265) && looksAtCar(), "a look behind held as it starts: there at once");
        // what the mod is told, twice a second
        g_chasedSaid = 0;
        g_chasedJson[0] = 0;
        for (int i = 0; i < 125; i++) chaseYaw(0.5), frame(20);  // two seconds
        CHECK(g_chasedSaid >= 3 && g_chasedSaid <= 5 && has(g_chasedJson, "\"ok\":true,\"frames\":3") && has(g_chasedJson, "\"lens\":true"),
              "the mod is told twice a second how many frames were placed");
        CHECK(has(g_logged, "the one camera places the view"), "and the log says once that it works");
        // nonsense from the mod
        chase("{\"on\":1,\"yaw\":\"x\"}");
        CHECK(!g_chaseView.on, "no yaw: not on");
        chase("{\"on\":1,\"yaw\":1e30,\"dist\":-4,\"height\":900,\"fov\":999}");
        CHECK(!g_chaseView.on, "a yaw that is no angle: not on");
        chase("{\"on\":1,\"yaw\":1,\"dist\":-4,\"height\":900,\"fov\":999,\"rate\":1e9}");
        CHECK(g_chaseView.on && g_chaseView.dist == 1 && g_chaseView.height == 15 && g_chaseView.lens == 120 && g_chaseView.rate == 20,
              "values out of range are held to it");
        chase("garbage");
        CHECK(!g_chaseView.on, "not JSON: off");
    }
    // The rule worked out here on every drawn frame ("rule"): main.lua's own, from the car's place on each frame. The
    // mod's word brings the rule's numbers, a held look, and where its own swing is, to begin from.
    {
        int anew = 1;
        double modYaw = 0;  // the mod's own swing, from the nose (radians): where the rule begins
        double grade = 0;
        const auto rule = [&](double look = 0, double v = 0, const char* more = "") {
            const double nose = noseYaw(d);
            char json[640];
            snprintf(json, sizeof(json), "{\"on\":1,\"yaw\":%.9g,\"dist\":5.5,\"height\":1.6,\"aim\":0.7,\"gx\":%g,\"gy\":0,"
                     "\"fov\":62,\"rule\":1,\"swing\":0.9,\"lag\":5,\"ease\":8,\"dead\":0.13962634,\"din\":0.8,\"still\":0.7,"
                     "\"quiet\":0.04363323,\"turn\":0.13962634,\"dslide\":0.10471976,\"straight\":0.01745329,"
                     "\"doff\":0.01745329,\"far\":2.0943951,\"look\":%.9g,\"tvx\":%.9g,\"tvy\":%.9g,\"anew\":%d%s}",
                     nose + modYaw + look, grade, look, v * std::cos(nose), v * std::sin(nose), anew, more);
            chase(json);
        };
        // where the view looks along, in the mod's measure, and how far that is round from behind the nose (degrees,
        // + = towards the car's right)
        const auto viewYaw = [&] {
            const neckfx::Vec c = fromCar();
            return std::atan2(-c.y, -c.x);
        };
        const auto turned = [&] { return std::remainder(noseYaw(d) - viewYaw(), 6.283185307179586) * kRad; };
        const auto settle = [&](double v) {
            g_chaser = Chaser();
            modYaw = 0;
            for (int i = 0; i < 40; i++) rule(0, v), frame(v);
        };
        settle(20);
        CHECK(ours(noseYaw(d)) && looksAtCar(), "rule: straight on, behind the nose, 5.5 m back and 1.6 m up as ever");

        // a slow tight turn: the view trails the nose by the spring's lag (twice the turning speed over cam_lag), the
        // same on every frame whether the mod is run on it or not
        const Drive from = d;
        const uint64_t nowWas = g_testNow;
        std::vector<double> every, third;
        for (int pass = 0; pass < 2; pass++) {
            d = from, g_testNow = nowWas;
            settle(3);
            for (int i = 0; i < 300; i++) {
                if (pass == 0 || i % 3 == 0) rule(0, 3);
                frame(3, 0, 40);
                (pass == 0 ? every : third).push_back(turned());
            }
        }
        double apart = 0, jerk = 0;
        for (size_t i = 0; i < every.size(); i++) apart = std::max(apart, std::fabs(every[i] - third[i]));
        for (size_t i = 2; i < every.size(); i++)
            jerk = std::max(jerk, std::fabs(every[i] - 2 * every[i - 1] + every[i - 2]));
        // (twice the turning speed over cam_lag is 16 degrees; a third of a degree less at 60 frames a second, where
        // each frame sees the nose where it was at the frame's start)
        CHECK(std::fabs(every.back() + 15.67) < 0.2, "a slow tight turn: the view trails the nose by 16 degrees, as the mod's spring has it");
        CHECK(apart < 1e-3, "the same view on every frame with the mod run on one frame in three as on all of them");
        CHECK(jerk < 0.05, "and no step in it: its turning changes by under a twentieth of a degree from frame to frame");

        // the dead point: the car swivels a few degrees and back, the view rests
        settle(20);
        const double rest = viewYaw();
        double moved = 0;
        for (int i = 0; i < 120; i++) {
            rule(0, 20), frame(20, 0, i < 30 ? 10 : (i < 90 ? -10 : 10));  // 5 degrees right, 5 left of straight, back
            moved = std::max(moved, std::fabs(std::remainder(viewYaw() - rest, 6.283185307179586)) * kRad);
        }
        CHECK(moved < 0.01, "the car swivels 5 degrees each way: the view rests (the dead point)");

        // a slide of 30 degrees to the right, held: the view goes 27 of them (cam_swing 0.9), eased, never jumping
        settle(20);
        double was = 0, most = 0, early = 0;
        bool onward = true, good = true;
        for (int i = 0; i < 420; i++) {
            rule(0, 20), frame(20, 30, 0);
            const double t = turned();
            most = std::max(most, std::fabs(t - was));
            onward = onward && t >= was - 1e-3;
            was = t;
            if (i == 5) early = t;
            good = good && looksAtCar();
        }
        CHECK(std::fabs(was - 27) < 0.3, "a held slide of 30 degrees: the view is 27 degrees round towards where the car goes");
        CHECK(early < 1 && most < 1.0 && most > 0.1 && onward && good,
              "eased there: at rest for the first tenth of a second, never a degree a frame, never back");
        // the same slide at 30 and at 120 frames a second: the same view, a second in (while it turns at its fastest,
        // 40 degrees a second: within what a frame of 30 a second makes of that) and once it is there
        double at30 = 0, at120 = 0, end30 = 0, end120 = 0;
        for (int rate : {30, 120}) {
            settle(20);
            for (int i = 0; i < rate * 3; i++) {
                rule(0, 20);
                d.frame(20, 30, 0, 1.0 / rate), gameFollow(d), tick(), finalizeAt(kFollowCallA);
                if (i == rate - 1) (rate == 30 ? at30 : at120) = turned();
            }
            (rate == 30 ? end30 : end120) = turned();
        }
        CHECK(at30 > 8 && std::fabs(at30 - at120) < 2.5 && std::fabs(end30 - end120) < 0.3 && std::fabs(end120 - 27) < 1.5,
              "the same view at 30 and at 120 frames a second: a second into the slide, and at its end");
        // let go: back behind the nose
        for (int i = 0; i < 360; i++) rule(0, 20), frame(20);
        CHECK(std::fabs(turned()) < 0.2, "the slide over: behind the nose again");
        // backing up: the car goes the other way from its nose, and the view stays behind the nose
        settle(0);
        for (int i = 0; i < 180; i++) rule(0, 0), frame(8, 180, 0);
        CHECK(std::fabs(turned()) < 0.2, "backing up: no swing");
        // the player's look, on top
        settle(20);
        rule(3.14159265, 20);
        frame(20);
        CHECK(ours(noseYaw(d) + 3.14159265) && looksAtCar(), "a look behind: there at once");
        rule(0, 20);
        frame(20);
        CHECK(ours(noseYaw(d)), "and back at once");
        // His word (Dec 23, 3:35 AM): "make sure there is no more camera switches ... the reverse camera is still a
        // switch ... make sure they aren't switches, and it is using the new frame by frame method". With "looks"
        // (seconds) in the mod's word, a look is swung round the car on every drawn frame, and back.
        {
            const double kPi = 3.14159265358979;
            const char* quick = ",\"looks\":0.3";
            // how far the view has gone round the car since MARK (degrees, + = counter-clockwise), frame by frame
            double round = 0, before = 0, mostStep = 0, least = 0;
            bool good = true;
            const auto mark = [&] { round = mostStep = least = 0, good = true, before = viewYaw() - noseYaw(d); };
            const auto look = [&](double to, const char* more, int frames, double v = 20, double slide = 0) {
                for (int i = 0; i < frames; i++) {
                    rule(to, v, more), frame(v, slide);
                    const double now = viewYaw() - noseYaw(d), step = std::remainder(now - before, 2 * kPi) * kRad;
                    before = now, round += step;
                    mostStep = std::max(mostStep, std::fabs(step)), least = std::min(least, step);
                    good = good && looksAtCar();
                }
            };
            settle(20);
            mark();
            look(kPi, quick, 1);
            const double first = round;
            look(kPi, quick, 17);
            CHECK(first > 0.5 && first < 8 && round > 169 && round < 180 && mostStep < 18 && least > -1e-3 && good,
                  "a look behind is swung round the car: begun softly, under 18 degrees in any frame, never back, on the car "
                  "on every frame, and all but there in 0.3 s");
            look(kPi, quick, 60);
            CHECK(std::fabs(round - 180) < 0.02 && ours(noseYaw(d) + kPi) && looksAtCar(), "then exactly behind, and at rest there");
            mark();
            look(0, quick, 18);
            const double back = round;
            look(0, quick, 60);
            CHECK(back < -169 && mostStep < 18 && std::fabs(round + 180) < 0.02 && ours(noseYaw(d)) && good,
                  "let go: swung back the way it came, to exactly behind the nose");
            // to a side and on: the short way round each time
            mark();
            look(kPi / 2, quick, 80);
            const double side = round;
            look(kPi, quick, 80);
            const double behind = round;
            look(-kPi / 2, quick, 80);
            const double other = round;
            look(0, quick, 80);
            CHECK(std::fabs(side - 90) < 0.05 && std::fabs(behind - 180) < 0.05 && std::fabs(other - 270) < 0.05 &&
                  std::fabs(round - 360) < 0.05 && mostStep < 9 && good && ours(noseYaw(d)),
                  "to a side, on to behind, on to the other side, let go: a quarter turn each, the short way, never 9 degrees a frame");
            // one side straight to the other (the stick thrown across): back past the view behind the car
            mark();
            look(kPi / 2, quick, 80);
            look(-kPi / 2, quick, 80);
            const double across = round;
            look(0, quick, 80);
            CHECK(std::fabs(across + 90) < 0.05 && std::fabs(round) < 0.05, "from one side to the other: through the view behind the car");
            // let go of a tenth of a second in: it turns back from where it has got to
            mark();
            look(kPi, quick, 6);
            const double part = round;
            look(0, quick, 4);
            const double on = round;
            look(0, quick, 80);
            CHECK(part > 60 && part < 110 && on > part - 30 && on < part + 15 && mostStep < 18 && std::fabs(round) < 0.05 && good,
                  "let go of a tenth of a second in: no jump back, the view turns round from where it has got to");
            // pressed again as it comes back: on round to behind from there
            mark();
            look(kPi, quick, 80);
            look(0, quick, 6);
            look(kPi, quick, 80);
            CHECK(std::fabs(round - 180) < 0.05 && mostStep < 18, "pressed again on its way back: round to behind again from there");
            look(0, quick, 80);
            // the same swing at 30 and at 120 frames a second
            double at[2] = {0, 0};
            int n = 0;
            for (int rate : {30, 120}) {
                settle(20);
                for (int i = 0; i < rate / 5; i++) {
                    rule(kPi, 20, quick);
                    d.frame(20, 0, 0, 1.0 / rate), gameFollow(d), tick(), finalizeAt(kFollowCallA);
                }
                at[n++] = std::remainder(viewYaw() - noseYaw(d), 2 * kPi) * kRad;
            }
            CHECK(at[0] > 140 && at[0] < 155 && std::fabs(at[0] - at[1]) < 0.3, "the same swing at 30 and at 120 frames a second");
            // the reversing view's own pace
            settle(20);
            mark();
            look(kPi, ",\"looks\":0.5", 30);
            const double half = round;
            look(kPi, ",\"looks\":0.5", 90);
            CHECK(half > 169 && half < 180 && mostStep < 11 && std::fabs(round - 180) < 0.02 && good,
                  "at half a second (the view behind when backing up): all but there in half a second, under 11 degrees a frame");
            // His word (Jan 1, 2:41 PM): "the reverse camera is too aggressive of a switch. It needs to be smoother. And then
            // once you're done holding R3, it should instantly come back and recenter smoothly." With "soft" the pull itself
            // comes up bit by bit: nearly twice as long as the quick one above, and a quarter of its jerk.
            {
                const char* const there = ",\"looks\":0.9625,\"soft\":1";
                const char* const ahead = ",\"looks\":0.818,\"soft\":1";
                struct Turn { double most = 0, change = 0, first = 0, at[4] = {0, 0, 0, 0}; };
                const auto turn = [&](double to, const char* more, int frames) {  // how evenly it goes, degrees a second
                    Turn t;
                    double rate = 0, was = round;
                    for (int i = 0; i < frames; i++) {
                        look(to, more, 1);
                        const double now = std::fabs(round - was) * 60;
                        t.most = std::max(t.most, now), t.change = std::max(t.change, std::fabs(now - rate));
                        if (!i) t.first = now;
                        if (i == 11) t.at[0] = round;
                        if (i == 29) t.at[1] = round;
                        if (i == 57) t.at[2] = round;
                        rate = now, was = round;
                    }
                    return t;
                };
                settle(20), mark();
                const Turn in = turn(kPi, there, 150);
                CHECK(in.most < 340 && in.change < 45 && in.first < 45 && in.at[0] > 10 && in.at[0] < 30 && in.at[1] > 95 && in.at[1] < 125 && in.at[2] > 168 &&
                          least > -1e-3 && good && std::fabs(round - 180) < 0.02 && ours(noseYaw(d) + kPi),
                      words("soft, the look behind takes hold bit by bit: %.0f degrees a second at the most, changing by %.0f a frame, and exactly behind", in.most, in.change));
                mark();
                const Turn out = turn(0, ahead, 150);
                CHECK(out.most < 400 && out.change < 60 && out.at[0] < -12 && out.at[1] < -115 && out.at[2] < -172 && std::fabs(round + 180) < 0.02 && ours(noseYaw(d)) && good,
                      words("let go of: back from that very frame on, %.0f degrees a second at the most, changing by %.0f a frame, and exactly ahead", out.most, out.change));
                // the quick one, for the difference
                settle(20), mark();
                const Turn was = turn(kPi, ",\"looks\":0.5", 150);
                CHECK(was.most > 1.7 * in.most && was.change > 3 * in.change, words("(before: %.0f, changing by %.0f)", was.most, was.change));
                look(0, quick, 120);
                // let go of at any time on the way: it turns about without a jerk, and never goes past the middle
                double past = 0, most = 0, change = 0, on = 0;
                int about = 0;
                for (int held = 1; held <= 70; held += 3) {
                    settle(20), mark();
                    turn(kPi, there, held);
                    double top = round;  // (how far it still goes on round, and for how long)
                    for (int i = 0; i < 130; i++) {
                        const double from = round;
                        const Turn t = turn(0, ahead, 1);
                        if (round > top) on = std::max(on, round - from), about = std::max(about, i + 1), top = round;
                        most = std::max(most, t.most);
                    }
                    past = std::min(past, round);
                    change = std::max(change, top);
                }
                CHECK(past > -0.05 && most < 400 && change < 180 && std::fabs(round) < 0.05 && good && ours(noseYaw(d)),
                      words("let go of on the way there: it turns about and is ahead again, never past it (%.0f degrees a second at the most)", most));
                CHECK(about <= 12, words("and is on its way back within a fifth of a second (%.0f frames at 60 a second)", about));
                // "soft" and no time for it: there at once, as ever
                settle(20);
                rule(kPi, 20, ",\"soft\":1"), frame(20);
                CHECK(ours(noseYaw(d) + kPi), "soft, and no time for it: there at once");
                rule(0, 20), frame(20);
            }
            // which way round: on round the side the view already leans to (in a slide), else counter-clockwise
            double way[2] = {0, 0};
            n = 0;
            for (double slide : {30.0, -30.0}) {
                settle(20);
                for (int i = 0; i < 300; i++) rule(0, 20), frame(20, slide, 0);
                mark();
                look(kPi, quick, 5, 20, slide);
                way[n++] = round;
            }
            CHECK(way[0] < -20 && way[1] > 20, "in a slide the look goes on round the side the view leans to");
            // The mod stands aside (the phone, the game's wheel) or falls silent with the view behind: the look swings
            // back first, then the view is eased to the game's own. Never a cut, and it doesn't stay behind.
            for (int silent = 0; silent < 2; silent++) {
                settle(20);
                look(kPi, quick, 80);
                mark();
                if (!silent) chase("{\"on\":0}");
                bool whole = true;
                for (int i = 0; i < 150; i++) {
                    frame(20);
                    const double now = viewYaw() - noseYaw(d), step = std::remainder(now - before, 2 * kPi) * kRad;
                    before = now, mostStep = std::max(mostStep, std::fabs(step));
                    whole = whole && sound(followPose());
                }
                d.frame(20, 0, 0), gameFollow(d);
                const Pose game = followPose();
                tick();
                finalizeAt(kFollowCallA);
                CHECK(mostStep < 18 && whole && same(game, followPose()),
                      silent ? "the mod silent with the view behind: swung back, then the game's own camera, no cut"
                             : "switched off with the view behind: swung back, then the game's own camera, no cut");
            }
            // a look held as the camera comes, the game's own view behind the car: the view comes first (a third of
            // a second), then the look is swung round from there
            g_chaser = Chaser();
            for (int i = 0; i < 40; i++) frame(20);
            mark();
            look(kPi, quick, 20);
            const double start = round;
            look(kPi, quick, 100);
            CHECK(std::fabs(start) < 1 && mostStep < 18 && ours(noseYaw(d) + kPi) && looksAtCar(),
                  "a look held as the camera comes: no cut to it, swung round once the view is whole");
            look(0, quick, 80);
            // the game's own view looks behind as well (its own look behind): ours comes looking that way, no swing
            const auto gameBehind = [&](bool word) {
                if (word) rule(kPi, 20, quick);
                d.frame(20, 0, 0), gameFollow(d, 6.5, 1.9, 180), tick(), finalizeAt(kFollowCallA);
            };
            for (int i = 0; i < 40; i++) frame(20);  // (the mod's word of before has gone stale)
            g_chaser = Chaser();
            for (int i = 0; i < 10; i++) gameBehind(false);
            double jump = 0;
            for (int i = 0; i < 60; i++) {
                const neckfx::Vec was = fromCar();
                gameBehind(true);
                const neckfx::Vec now = fromCar(), moved = now + was * -1.f;
                jump = std::max(jump, double(std::sqrt(neckfx::dot(moved, moved))));
            }
            CHECK(jump < 0.2 && ours(noseYaw(d) + kPi) && looksAtCar(),
                  "the game's own view behind as well: ours comes looking that way, eased from it, no swing");
            for (int i = 0; i < 40; i++) rule(0, 20, quick), frame(20);
            // ---- Coming in. His word, Dec 31, on getting into a car from the foot camera: "twitchy and very
            // aggressive", and of the first answer to that: "the foot to drift isnt smooth enought yet". With smooth
            // switching on the view begins looking the way the picture looks, WHOLE on one frame once the finished
            // frames are looked at (that change is glided over there: flight_test), and swings round the car from
            // there to where the rule has it.
            {
                struct Came {
                    int at0 = -1;          // the frame it was placed on first
                    double first = 0;      // degrees round from behind the nose the view is on that frame
                    double off = 0;        // metres from the game's own camera on that frame
                    double weight = 0;     // and how much of the view it was (1: whole)
                    ViceChaseFrame said{}; // ... and what it said of that frame
                    int arrivals = 0;      // how often it said that the view changes
                    double mostTurn = 0;   // the most the view's direction turned in a frame after that, degrees
                    double mostMove = 0;   // and the most its place went, metres
                    double early = 0;      // degrees it turned on the two frames after it came
                    double leastTurn = 1e9;  // and the least in a frame over the half second after
                    double at[4] = {};     // degrees round after 0.35, 0.5, 1.2 and 1.7 s
                    double opposite = 2;   // the least the game's view and ours agreed while one was eased to the other
                    bool onCar = true;     // on the car on every frame once the view was whole
                };
                static char told[400];
                const auto with = [](const char* format, double a = 0) { return snprintf(told, sizeof(told), format, a), told; };
                struct How {
                    int rate = 60;                 // frames a second
                    double asks = 1e9, later = 0;  // from ASKS seconds on the mod asks for the look LATER
                    const char* more = ",\"looks\":0.3";
                    unsigned seen = 100;           // ms the finished frames have been looked at (0: they aren't)
                    double pic = 1e9;              // the picture (the director's last frame) looks this many degrees round;
                    double picTurns = 0;           // ... and turns at this many degrees a second; 1e9: no such frame
                    double v = 0;                  // the car goes at this speed
                    bool sat = true;               // he sat down a moment ago
                };
                // The game's own view ROUND degrees round from behind the nose, 6.5 m off; the mod asks for LOOK; for
                // SECONDS.
                const auto comes = [&](double gameRound, double held, double seconds, How h = How()) {
                    const int rate = h.rate;
                    double round = h.pic;
                    const auto game = [&] {
                        d.frame(h.v, 0, 0, 1.0 / rate), gameFollow(d, 6.5, 1.9, gameRound);
                        memset(g_director + kDirectorFrame, 0, sizeof(Pose));
                        if (h.pic < 1e8) {
                            // (the picture: the game's own follow camera's place, looking ROUND degrees round)
                            gameFollow(d, 6.5, 1.9, round);
                            memcpy(g_director + kDirectorFrame, g_fcam + 0x20, sizeof(Pose));
                            gameFollow(d, 6.5, 1.9, gameRound);
                            round += h.picTurns / rate;
                        }
                    };
                    const int show = g_chaseSaid.show;
                    for (int i = 0; i < rate; i++) game(), tick(), finalizeAt(kFollowCallA);  // (the mod's word has gone stale)
                    g_chaseSaid = ChaseSaid(), g_chaseSaid.seen = h.seen, g_chaseSaid.show = show;
                    g_chaser = Chaser();
                    g_satAt.store(h.sat ? g_testNow : g_testNow - 60000);
                    round = h.pic;
                    Came c;
                    double before = 0;
                    neckfx::Vec was{};
                    const int frames = int(seconds * rate + 0.5);
                    for (int i = 0; i < frames; i++) {
                        const double t = double(i + 1) / rate;
                        game();
                        const Pose own = followPose();
                        rule(t > h.asks ? h.later : held, h.v, h.more);
                        tick(), finalizeAt(kFollowCallA);
                        const Pose p = followPose();
                        const neckfx::Vec place = fromCar();
                        const double now = std::atan2(double(p.forward.y), double(p.forward.x));
                        const bool placed = g_chaseWeight.load() > 0;
                        if (placed && c.at0 < 0) {
                            c.at0 = i, c.first = turned(), c.weight = g_chaseWeight.load(), c.said = g_chaseSaid.last;
                            const neckfx::Vec gap = between(own.at, p.at);
                            c.off = std::sqrt(neckfx::dot(gap, gap));
                        } else if (placed) {
                            const double step = std::remainder(now - before, 2 * kPi) * kRad;
                            c.mostTurn = std::max(c.mostTurn, std::fabs(step));
                            if (i - c.at0 <= 2) c.early += step;
                            if (i - c.at0 <= rate / 2) c.leastTurn = std::min(c.leastTurn, std::fabs(step));
                            const neckfx::Vec moved = place + was * -1.f;
                            c.mostMove = std::max(c.mostMove, double(std::sqrt(neckfx::dot(moved, moved))));
                        }
                        before = now, was = place;
                        if (placed && g_chaseWeight.load() < 1) c.opposite = std::min(c.opposite, double(neckfx::dot(own.forward.vec(), p.forward.vec())));
                        else if (placed) c.onCar = c.onCar && looksAtCar();
                        const double marks[4] = {0.35, 0.5, 1.2, 1.7};
                        for (int m = 0; m < 4; m++)
                            if (std::fabs(t - marks[m]) < 0.5 / rate) c.at[m] = turned();
                    }
                    c.arrivals = g_chaseSaid.arrivals;
                    memset(g_director + kDirectorFrame, 0, sizeof(Pose));
                    return c;
                };
                onSmooth("viceunleashed:smooth", "{\"s\":0.45}", nullptr);
                // he got in at the door: the game's view looks at the car's side, a quarter turn round
                Came c = comes(90, 0, 3);
                printf("     coming in from a quarter turn round: on frame %d, %.1f degrees round, whole (%.0f), %.2f m off the "
                       "game's camera; %.1f after 0.35 s, %.1f after 0.5, %.1f after 1.2; %.2f degrees a frame at the most, %.3f m\n",
                       c.at0, c.first, c.weight, c.off, c.at[0], c.at[1], c.at[2], c.mostTurn, c.mostMove);
                CHECK(c.at0 == 2 && c.weight == 1 && std::fabs(c.first - 90) < 0.5,
                      "the game's view a quarter turn round as the camera comes: ours waits two frames for the car's going, "
                      "then is there whole, looking that way");
                CHECK(c.arrivals == 1 && c.said.arrives && c.said.whole && !c.said.watch && c.said.times == kArriveTimes &&
                          c.said.lens == 62 && c.said.ms == d.ms - uint32_t(std::lround((3 * 60 - 3) * 1000.0 / 60)),
                      "and says so to the finished frame's side, once: the view changes on this frame, twice the usual "
                      "glide for getting in, its lens, the game's time");
                {
                    Pose said;
                    memcpy(&said, g_chaseSaid.last.pose, sizeof(said));
                    printf("     (said: %d frames, the last one for the game's time %u of %u, whole %d, arrives %d, as written %d)\n",
                           g_chaseSaid.frames, g_chaseSaid.last.ms, unsigned(d.ms), g_chaseSaid.last.whole, g_chaseSaid.last.arrives,
                           same(said, followPose()));
                    CHECK(same(said, followPose()) && g_chaseSaid.last.whole && !g_chaseSaid.last.arrives &&
                              g_chaseSaid.frames == 3 * 60 - 2 && g_chaseSaid.last.ms == d.ms,
                          "every frame after it is said too, as it was written: whole, and no change of view");
                }
                // (6.5 m back and 1.9 up to 5.5 and 1.6, along the same line: that is for the glide to go)
                CHECK(c.off > 0.9 && c.off < 1.2, "its place is its own from that frame: a metre from the game's camera");
                CHECK(c.at[0] > 50 && c.at[1] > 33 && c.at[2] < 6.5 && c.at[2] > 0.5,
                      "and swings round the car from there: most of the way still to go after a third of a second, all but there after 1.2 s");
                printf("     (on its first two frames it turned %.2f degrees; on the car %d)\n", c.early, c.onCar);
                CHECK(c.mostTurn < 2.5 && c.mostTurn > 1.5 && c.mostMove < 0.25 && c.onCar && std::fabs(c.early) < 1,
                      "under 2.5 degrees in any frame, a quarter of a metre at the most, off from a stand, on the car all the way");
                CHECK(ours(noseYaw(d)) && looksAtCar() && g_chaser.arrive == 0 && g_chaser.swing.at() == 0,
                      "then exactly behind the nose, and at rest there");
                // he walked up to the car's nose: the two look opposite ways
                c = comes(180, 0, 7);
                printf("     coming in from half a turn round: %.1f degrees round on the first frame; %.1f after 0.5 s, %.1f "
                       "after 1.7; %.2f degrees a frame at the most, %.3f m\n", c.first, c.at[1], c.at[3], c.mostTurn, c.mostMove);
                CHECK(std::fabs(std::fabs(c.first) - 180) < 0.5 && c.weight == 1, "the game's view looks at the car's nose: no cut to behind it, ours begins looking as it does");
                CHECK(c.mostTurn < 3.4 && c.mostMove < 0.34 && c.onCar && std::fabs(c.at[3]) < 12,
                      "and swings half round the car: under 3.4 degrees in any frame, all but there after 1.7 s");
                CHECK(ours(noseYaw(d)) && looksAtCar(), "then exactly behind the nose");
                // from the left as from the right
                c = comes(-90, 0, 3);
                CHECK(std::fabs(c.first + 90) < 0.5 && c.at[1] < -33 && c.mostTurn < 2.5 && ours(noseYaw(d)), "from the other side: the same, the other way round");
                // next to nothing to swing
                c = comes(4, 0, 2);
                CHECK(g_arrived.load() == 3 && ours(noseYaw(d)) && looksAtCar() && c.mostTurn < 0.5 && std::fabs(c.first - 4) < 0.2,
                      "the game's view 4 degrees round: begun there too, and round the little way as calmly");
                // a look held as it comes (backing up): from where the game's view looks round to it, softly
                c = comes(0, kPi, 7);
                printf("     a look behind held as it comes: %.1f degrees round on the first frame, %.1f after 0.35 s, %.2f a frame at the most\n",
                       c.first, c.at[0], c.mostTurn);
                CHECK(std::fabs(c.first) < 0.5 && std::fabs(c.at[0]) > 20 && std::fabs(c.at[0]) < 75 && c.mostTurn < 3.4 &&
                          ours(noseYaw(d) + kPi) && looksAtCar(),
                      "a look behind held as the camera comes: swung round to from the game's view, softly");
                // the game's own view looks behind as well: nothing to swing
                c = comes(180, kPi, 1);
                CHECK(g_arrived.load() == 4 && c.mostTurn < 0.5 && ours(noseYaw(d) + kPi), "the game's own view behind as well: ours comes looking that way, no swing");
                // He asks for a look while it swings in (a touch of the right stick, his log of Dec 31: all that was
                // left of the swing went at the look's quick pace, 87 degrees at 518 a second). The look goes round
                // at its own pace, on top; the swing goes on as calmly as it was.
                {
                    How h;
                    h.asks = 0.15, h.later = 30 / kRad;
                    c = comes(90, 0, 5, h);
                    printf("     a look of 30 degrees asked for 0.15 s in: %.1f degrees round after 0.5 s, %.2f a frame at the most\n",
                           c.at[1], c.mostTurn);
                    // (30 degrees at a look's pace are 2.9 a frame at the most, the swing goes 2 a frame then, the same
                    // way round; after half a second the swing has 42 degrees to go and the look is all but there)
                    CHECK(ours(noseYaw(d) + 30 / kRad) && c.mostTurn < 5.2 && std::fabs(c.at[1] - (42.2 - 30)) < 3,
                          "a look to the side asked for as it swings in: on top of the swing, which goes on calmly (it went the rest at 8 degrees a frame)");
                    h.asks = 0.6, h.later = kPi;
                    c = comes(90, 0, 5, h);
                    CHECK(ours(noseYaw(d) + kPi) && c.mostTurn > 12 && c.mostTurn < 20,
                          "the view behind asked for meanwhile: round at that look's own pace, the swing under it");
                }
                // the same at 30 and at 120 frames a second
                How at30, at120;
                at30.rate = 30, at120.rate = 120;
                const Came slow = comes(120, 0, 3, at30), fast = comes(120, 0, 3, at120);
                printf("     at 30 and at 120 frames a second: %.2f and %.2f degrees round after 0.5 s, %.2f and %.2f after 1.2\n",
                       slow.at[1], fast.at[1], slow.at[2], fast.at[2]);
                // (it sets off two frames after the camera is wanted, which is 75 ms later at 30 than at 120: at 0.5 s
                // the view goes round at 130 degrees a second, so that is 10 degrees there, and little at the end)
                CHECK(std::fabs(slow.at[1] - fast.at[1]) < 11 && std::fabs(slow.at[2] - fast.at[2]) < 3 && slow.at[1] > 50 &&
                          slow.mostTurn < 2 * 2.95 && fast.mostTurn < 2.95 / 2 && slow.at0 == 2 && fast.at0 == 2,
                      "the same swing at 30 and at 120 frames a second, but for the frames it sets off later");
                // how long a change of view takes is the menu's: twice as long, twice the time
                onSmooth("viceunleashed:smooth", "{\"s\":0.9}", nullptr);
                c = comes(90, 0, 8);
                CHECK(c.at[2] > 15 && c.mostTurn < 1.3 && ours(noseYaw(d)), "smooth switching at 0.9 s: the swing takes twice as long");
                // the mod's numbers for it, for tuning while the game runs
                g_logged[0] = 0;
                onSmooth("viceunleashed:smooth", "{\"s\":0.45,\"arrive\":0.3,\"aturn\":0}", nullptr);
                CHECK(has(g_logged, "the drift camera as it comes in, as the mod says now: it swings round from the picture's view in 0.30 s, and 0.00 s more for half a turn") &&
                          has(g_logged, "glided over in 2.0 times the usual length; the finished frame is put right"),
                      "the mod says other numbers for it: the log has them");
                c = comes(90, 0, 2);
                CHECK(c.at[0] < 6 && ours(noseYaw(d)), "0.3 s and nothing more for the turn: all but there after a third of a second");
                g_logged[0] = 0;
                onSmooth("viceunleashed:smooth", "{\"s\":0.45,\"arrive\":0.3,\"aturn\":0}", nullptr);
                CHECK(!has(g_logged, "as it comes in"), "said again: nothing new, nothing logged");
                onSmooth("viceunleashed:smooth", "{\"s\":0.45,\"arrive\":\"x\",\"aturn\":-9}", nullptr);
                c = comes(180, 0, 3);
                CHECK(std::isfinite(c.mostTurn) && sound(followPose()) && ours(noseYaw(d)), "numbers that aren't any, or out of range: held to it, the camera sound");
                // how many times the usual glide getting in takes, and whether the finished frame is put right
                g_logged[0] = 0;
                onSmooth("viceunleashed:smooth", "{\"s\":0.45,\"atimes\":1.5,\"ashow\":0}", nullptr);
                c = comes(90, 0, 1);
                CHECK(c.said.times == 1.5f && g_chaseSaid.show == 0 && has(g_logged, "in 1.5 times the usual length; the finished frame is left as the game makes it"),
                      "the mod says 1.5 times for getting in, and the finished frame left alone: said on, and logged");
                onSmooth("viceunleashed:smooth", "{\"s\":0.45,\"atimes\":99}", nullptr);
                c = comes(90, 0, 1);
                CHECK(c.said.times == 4 && g_chaseSaid.show == 1, "99 times is held to 4, and the frame is put right again");
                onSmooth("viceunleashed:smooth", "{\"s\":0.45}", nullptr);
                CHECK(has(g_logged, "its numbers are as built again") && arriveTime(0, 0.45f) == kArrive, "none said: as built again");
                // the log says how it came in
                g_logged[0] = 0;
                g_testNow += 4000;
                c = comes(90, 0, 1.3);
                CHECK(has(g_logged, "the drift camera came in looking 90 degrees round from where its rule has it, as the game's own view did, and swings round the car from there in 1.20 s"),
                      "the log says how it came in");

                // ---- what it takes over from: the picture, which isn't always the follow camera's own frame
                {
                    // the picture looks 60 degrees round while the game's follow camera is behind the car already
                    // (the game on its way from one of its cameras to the other): ours begins where the picture looks
                    How h;
                    h.pic = 60;
                    c = comes(0, 0, 5, h);
                    CHECK(std::fabs(c.first - 60) < 0.5 && std::fabs(c.said.off - 60) < 0.5 && ours(noseYaw(d)),
                          "the picture looks 60 degrees round, the follow camera behind the car: ours begins where the "
                          "picture looks, and says how far apart the two were");
                    // ... and it turns at 40 degrees a second towards behind the car: the swing goes on at that
                    h.pic = 60, h.picTurns = -40;
                    c = comes(0, 0, 5, h);
                    // (it had turned on for the two frames waited, and it turns on over the frame ours comes in on)
                    // (40 degrees a second are 1.33 in two frames, and the swing's own setting off on top)
                    CHECK(std::fabs(c.first - (60 - 40 * 3 / 60.0)) < 0.2 && c.early > 1.2 && c.early < 2.2 && ours(noseYaw(d)),
                          with("the picture turns at 40 degrees a second: ours turns on at that from its first frame (%.2f degrees in two frames)", c.early));
                    // away from where the swing goes: it turns back softly, no cut
                    h.pic = 60, h.picTurns = 40;
                    c = comes(0, 0, 6, h);
                    printf("     the picture turning away at 40 degrees a second: %.2f degrees on its first two frames, %.2f a frame at the most\n",
                           c.early, c.mostTurn);
                    CHECK(c.early < -0.3 && c.mostTurn < 2.5 && ours(noseYaw(d)), "turning away from behind the car: on that way a moment, and back round softly");
                    // He turns the view with the stick just then, and goes on (his log, Jan 1, 2:46 AM: the picture
                    // twitched for a third of a second). The stick takes over a view that turns already.
                    h.pic = -20, h.picTurns = 150, h.more = ",\"looks\":0.3,\"orb\":1,\"sx\":1,\"sy\":0";
                    c = comes(0, 0, 2, h);
                    printf("     the stick held as it comes: the picture turned 2.5 degrees a frame, ours %.2f at the least and %.2f at the most over the next half second\n",
                           c.leastTurn, c.mostTurn);
                    CHECK(std::fabs(c.first - (-20 + 150 * 3 / 60.0)) < 0.2 && c.early < -4.9 && c.leastTurn > 2.4 && c.mostTurn < 3,
                          "the stick held as it comes: the view goes on turning, with no stop and no start in it");
                    const double flat = std::hypot(c.said.goes[0], c.said.goes[1]);
                    CHECK(std::fabs(flat - 150 / kRad * 5.5) < 0.1 && std::fabs(c.said.goes[2]) < 0.01, "and it says that it goes round the car at that as it comes in");
                    h.more = How().more;
                    // a picture that cut between two frames turned at no speed worth the name
                    h.pic = 60, h.picTurns = 3000;
                    c = comes(0, 0, 7, h);
                    CHECK(c.mostTurn < 3.4 && ours(noseYaw(d)), "a picture that jumps about: no more of its turning than a calm swing's is taken on");
                }
                // the car's own going, for the glide to set off from
                {
                    How h;
                    h.v = 3;
                    c = comes(0, 0, 1, h);
                    const double nose = noseYaw(d);
                    CHECK(std::fabs(c.said.goes[0] - 3 * std::cos(nose)) < 0.05 && std::fabs(c.said.goes[1] - 3 * std::sin(nose)) < 0.05 &&
                              std::fabs(c.said.goes[2]) < 0.01, "a car that rolls at 3 m/s as he sits down: said with the frame it comes on");
                    c = comes(0, 0, 1);
                    CHECK(c.said.goes[0] == 0 && c.said.goes[1] == 0, "and one that stands: no going");
                }
                // a view come back to (not getting in): the usual glide
                {
                    How h;
                    h.sat = false;
                    c = comes(90, 0, 1, h);
                    CHECK(c.said.arrives && c.said.times == 1, "come back to while he drives: glided over once the usual length");
                }
                // the finished frames aren't looked at yet: it waits for them, a quarter of a second at the most
                {
                    How h;
                    h.seen = 30;  // (looked at, but for 30 ms only)
                    c = comes(90, 0, 5, h);
                    CHECK(c.at0 == 15 && c.weight < 0.1 && c.arrivals == 0 && !c.said.whole && c.off < 0.1 && ours(noseYaw(d)),
                          "the finished frames looked at for too short a time: after a quarter of a second it comes in the "
                          "old way, eased from the game's camera, and says no change of view");
                    h.seen = 0;
                    c = comes(90, 0, 5, h);
                    CHECK(c.at0 == 8 && c.weight < 0.1 && c.arrivals == 0 && ours(noseYaw(d)), "not looked at at all: the old way after 120 ms");
                    CHECK(c.opposite > -0.4, "... the two views never opposite while one is eased to the other");
                }
                // the game changes the follow camera it shows under the drift camera: said, for the finished frame to be looked at anew
                {
                    c = comes(90, 0, 1);
                    static uint8_t other[0x100];
                    const auto p = reinterpret_cast<uint64_t>(other);
                    memcpy(g_director + kDirectorActive, &p, 8);
                    g_regs.rsi = p;
                    const int watched = g_chaseSaid.watches;
                    // (that camera has the game's own place for it)
                    d.frame(0, 0, 0), gameFollow(d, 6.5, 1.9, 90), memcpy(other, g_fcam, sizeof(other));
                    rule(0, 0, ",\"looks\":0.3"), tick(), finalizeAt(kFollowCallA);
                    Pose there;
                    memcpy(&there, other + 0x20, sizeof(there));
                    CHECK(g_chaseSaid.watches == watched + 1 && g_chaseSaid.last.watch && g_chaseSaid.last.whole && !g_chaseSaid.last.arrives &&
                              memcmp(&there, g_chaseSaid.last.pose, sizeof(there)) == 0,
                          "the game shows another follow camera: the drift camera is placed in that one, and says the change");
                    d.frame(0, 0, 0), gameFollow(d, 6.5, 1.9, 90), memcpy(other, g_fcam, sizeof(other));
                    rule(0, 0, ",\"looks\":0.3"), tick(), finalizeAt(kFollowCallA);
                    CHECK(g_chaseSaid.watches == watched + 1 && !g_chaseSaid.last.watch, "once");
                    const auto back = reinterpret_cast<uint64_t>(g_fcam);
                    memcpy(g_director + kDirectorActive, &back, 8);
                    g_regs.rsi = back;
                }
                // the mod stands aside while the camera is whole: eased back to the game's as ever, and no longer said whole
                {
                    c = comes(0, 0, 1);
                    for (int i = 0; i < 5; i++) d.frame(0, 0, 0), gameFollow(d), chase("{\"on\":0}"), tick(), finalizeAt(kFollowCallA);
                    CHECK(!g_chaseSaid.last.whole && g_chaseWeight.load() < 1 && g_chaseWeight.load() > 0.4,
                          "the mod stands aside: eased back to the game's camera in a third of a second, said as not whole");
                    for (int i = 0; i < 30; i++) d.frame(0, 0, 0), gameFollow(d), chase("{\"on\":0}"), tick(), finalizeAt(kFollowCallA);
                    CHECK(g_chaseWeight.load() == 0, "and gone");
                }
                // a new height and aim for the vehicle (it was measured): gone to, no hop
                {
                    c = comes(0, 0, 1);
                    double worst = 0, last = fromCar().z;
                    for (int i = 0; i < 90; i++) {
                        const double nose = noseYaw(d);
                        char json[640];
                        snprintf(json, sizeof(json), "{\"on\":1,\"yaw\":%.9g,\"dist\":6.1,\"height\":1.9,\"aim\":1.0,\"fov\":62,\"rule\":1,"
                                 "\"look\":0,\"looks\":0.3,\"tvx\":0,\"tvy\":0,\"anew\":%d}", nose, anew);
                        chase(json);
                        d.frame(0, 0, 0), gameFollow(d), tick(), finalizeAt(kFollowCallA);
                        const double z = fromCar().z;
                        worst = std::max(worst, std::fabs(z - last)), last = z;
                    }
                    CHECK(worst < 0.016 && ours(noseYaw(d), 6.1, 1.9) && looksAtCar(1.0),
                          with("0.3 m higher and 0.6 m further off with no glide said: gone to in a little over half a second, "
                               "%.1f mm a frame at the most (it was there in one frame)", worst * 1000));
                }
                // smooth switching off: as it was, the view behind the car within a third of a second, a cut from opposite
                onSmooth("viceunleashed:smooth", "{}", nullptr);
                c = comes(90, 0, 1);
                CHECK(c.at0 == 0 && std::fabs(c.at[0]) < 0.5 && c.mostTurn > 5 && c.arrivals == 0 && !c.said.whole,
                      "smooth switching off: eased in behind the car within a third of a second, from its first frame, as it was");
                c = comes(180, 0, 1);
                CHECK(std::fabs(c.first) < 0.5 && c.off > 5, "and from opposite: there in one frame, as it was");
                for (int i = 0; i < 40; i++) rule(0, 20, quick), frame(20);
            }
            CHECK(has(g_helloJson, "\"looks\":true"), "the hello says the plugin swings the looks");
            chase("{\"on\":1,\"yaw\":0,\"rule\":1,\"looks\":99}");
            CHECK(g_chaseView.looks == 3, "a swing of 99 seconds is held to 3");
            chase("{\"on\":1,\"yaw\":0,\"rule\":1,\"looks\":-1}");
            CHECK(g_chaseView.looks == 0, "and one under nothing is none");
        }
        // over to the wheelie camera's place, the mod run on two frames of three: lower, further off and to the side.
        // How uneven the camera's way is: the most its step changes from one frame to the next, millimetres
        {
            const auto over = [&](bool glides) {
                settle(10);
                neckfx::Vec c0 = fromCar(), step0{};
                double worst = 0, t = 0, height = 1.6, dist = 5.5;
                for (int i = 0; i < 210; i++, t += 1.0 / 60) {
                    if (i % 3 != 1) {  // (as it was: the mod works the way over out, on its own frames)
                        const double u = std::min(t / 0.9, 1.0), e = glides ? 1 : u * u * (3 - 2 * u);
                        height = 1.6 - 1.1 * e, dist = 5.5 + 0.5 * e;
                        char json[640];
                        const double nose = noseYaw(d), look = 30 / kRad;
                        snprintf(json, sizeof(json), "{\"on\":1,\"yaw\":%.9g,\"dist\":%.6g,\"height\":%.6g,\"aim\":0.7,"
                                 "\"fov\":62,\"rule\":1,\"look\":%.9g,\"looks\":%g%s,\"tvx\":%.9g,\"tvy\":%.9g,\"anew\":%d}",
                                 nose + look, dist, height, look, glides ? 1.3 : 0.9, glides ? ",\"glide\":1.3" : "",
                                 10 * std::cos(nose), 10 * std::sin(nose), anew);
                        chase(json);
                    }
                    frame(10);
                    const neckfx::Vec c = fromCar(), step = c + c0 * -1.f, change = step + step0 * -1.f;
                    if (i > 1) worst = std::max(worst, 1000 * double(std::sqrt(neckfx::dot(change, change))));
                    c0 = c, step0 = step;
                }
                return worst;
            };
            const double before = over(false), after = over(true);
            printf("     over to the wheelie camera, unevenness: %.1f mm a frame in the mod's steps, %.1f glided\n", before, after);
            // (the mod's own steps are gone to softly as well now, in kPlaceLeast: a place said with no glide is no hop)
            CHECK(after < before && after < 12 && before < 25, "the wheelie camera's place is glided to: no steps on the way");
            CHECK(ours(noseYaw(d) + 30 / kRad, 6.0, 0.5) && looksAtCar(), "and there: 6 m off, half a metre up, 30 degrees round");
            CHECK(has(g_helloJson, "\"glides\":true"), "the hello says the plugin does that");
            settle(20);
            CHECK(ours(noseYaw(d)), "with no glide asked for a place is there at once, as ever");
        }
        // a boat on waves half a metre high, three seconds each: the camera keeps its height, and the horizon is still
        {
            const auto waves = [&](const char* heave, double& height, double& tilt) {
                settle(10);
                const double z0 = d.z;
                double low = 1e9, high = -1e9, least = 9, most = -9;
                for (int i = 0; i < 900; i++) {
                    d.z = z0 + 0.5 * std::sin(i / 60.0 * 2 * 3.14159265 / 3);
                    const double nose = noseYaw(d);
                    char json[500];
                    snprintf(json, sizeof(json), "{\"on\":1,\"yaw\":%.9g,\"dist\":9,\"height\":2.5,\"aim\":0.6,\"fov\":62,"
                             "\"rule\":1%s,\"tvx\":%.9g,\"tvy\":%.9g,\"anew\":%d}", nose, heave, 10 * std::cos(nose),
                             10 * std::sin(nose), anew);
                    chase(json), frame(10);
                    if (i < 360) continue;
                    const double z = d.z + fromCar().z, f = followPose().forward.z;
                    low = std::min(low, z), high = std::max(high, z), least = std::min(least, f), most = std::max(most, f);
                }
                d.z = z0, height = high - low, tilt = (most - least) * kRad;
                for (int i = 0; i < 60; i++) frame(10);
            };
            double rides, still, tilt0, tilt1;
            waves("", rides, tilt0), waves(",\"heave\":2.8", still, tilt1);
            printf("     on waves 1 m from low to high the camera moves %.2f m, steadied %.2f m\n", rides, still);
            CHECK(rides > 0.95 && still < 0.6 * rides, "wave smoothing: the waves move the camera much less");
            CHECK(tilt1 < 0.05, "and it doesn't nod with them");
            // up a wave far bigger than any: never left behind
            settle(10);
            chase("{\"on\":1,\"yaw\":0,\"rule\":1,\"heave\":99}");
            CHECK(g_chaseView.heave == 8, "a smoothing of 99 seconds is held to 8");
        }
        {   // the player's own look, and his aim (orbitfx.h; orbit_test.cpp has the rule itself)
            constexpr double kPi = 3.14159265358979323846;
            const auto looksUp = [&] { return std::asin(double(followPose().forward.z)) * kRad; };
            const auto looks = [&] { const Pose p = followPose(); return std::atan2(double(p.forward.y), double(p.forward.x)); };
            const auto hop = [&](const Pose& was) {  // from one frame to the next, metres against the car
                const neckfx::Vec m = between(was.at, followPose().at);
                return double(std::sqrt(neckfx::dot(m, m)));
            };
            const auto drive = [&](const char* more, int n, double v = 0, double turn = 0) {
                double most = 0, mostTurn = 0;
                for (int i = 0; i < n; i++) {
                    const Pose was = followPose(), car = carPose();
                    const double at = looks(), up = looksUp();
                    rule(0, v, more), frame(v, 0, turn);
                    const neckfx::Vec m = between(car.at, carPose().at);
                    most = std::max(most, std::fabs(hop(was) - std::sqrt(neckfx::dot(m, m))));
                    mostTurn = std::max({mostTurn, std::fabs(std::remainder(looks() - at, 2 * kPi)) * kRad, std::fabs(looksUp() - up)});
                }
                return std::max(most / 0.35, mostTurn / 4);  // (over 1: too much for one frame)
            };
            settle(0);
            const Pose plain = followPose();
            drive(",\"orb\":1", 30);
            CHECK(same(plain, followPose()), "the stick at rest: the camera is the rule's to the last bit");
            CHECK(drive(",\"orb\":1,\"sx\":1", 60) < 1, "the stick to the right: round the car, no frame jumps");
            CHECK(std::remainder(looks() - noseYaw(d), 2 * kPi) < -1.5 && looksAtCar(), "past a quarter turn, still looking at the car");
            const double stays = looks();
            drive(",\"orb\":1", 200);
            CHECK(std::fabs(std::remainder(looks() - stays, 2 * kPi)) * kRad < 12, "let go, standing: it stays there");
            drive(",\"orb\":1,\"sy\":1", 200);
            CHECK(std::fabs(looksUp() - 12) < 0.1 && fromCar().z >= 0.099, "up: to its end, and the camera not in the road");
            drive(",\"orb\":1,\"sy\":-1", 200);
            CHECK(std::fabs(looksUp() + 50) < 0.1 && looksAtCar(), "down: from high over the car");
            CHECK(drive(",\"orb\":1", 400, 20) < 1 && ours(noseYaw(d)), "driving off: back behind the car, softly, exactly where the rule has it");
            CHECK(drive(",\"orb\":2,\"top\":1", 90, 20) < 1, "a weapon comes out: the view goes up over the roof with no jump");
            CHECK(std::fabs(looksUp() + 3) < 0.05 && fromCar().z > 1.7, "over the roof, nearly level");
            CHECK(std::fabs(g_chaseLens.load() - 62 * 0.9) < 0.01, "a little closer in");
            {   // the middle of the picture passes over the roof, whichever way he aims
                bool clear = true;
                for (int i = 0; i < 400; i++) {
                    drive(i < 200 ? ",\"orb\":3,\"top\":1,\"sx\":1" : ",\"orb\":3,\"top\":1,\"sx\":1,\"sy\":0.5", 1, 20);
                    const neckfx::Vec c = fromCar(), f = followPose().forward.vec();
                    const float along = -(c.x * f.x + c.y * f.y) / (f.x * f.x + f.y * f.y);
                    clear = clear && c.z + f.z * along > 1.3f;
                }
                CHECK(clear, "the shot's way goes over his own roof all the way round");
            }
            drive(",\"orb\":3,\"top\":1", 20, 20, 60);
            const double aimed = looks();
            CHECK(drive(",\"orb\":3,\"top\":1", 240, 20, 60) < 1 && std::fabs(std::remainder(looks() - aimed, 2 * kPi)) * kRad < 0.1,
                  "firing while the car turns 60 degrees a second: the aim stands still in the world");
            CHECK(drive(",\"orb\":1,\"top\":1", 500, 20) < 1 && ours(noseYaw(d)), "the weapon away: back to the rule's");
            for (const char* aims : {"", ",\"sx\":0.6", ",\"sx\":0.5,\"sy\":0.7", ",\"sy\":-0.7"}) {
                // the weapon put away, whichever way he aimed: no dip on the way back
                const std::string gun = ",\"orb\":2,\"top\":0.75,\"half\":1";
                settle(0);
                drive(",\"orb\":1,\"top\":0.75,\"half\":1", 30, 20);
                const double rest = fromCar().z;
                drive(gun.c_str(), 90, 20), drive((gun + aims).c_str(), 40, 20), drive(gun.c_str(), 20, 20);
                const double from = fromCar().z;
                double least = from, was = from, up = 0, down = 0;
                for (int i = 0; i < 400; i++) {
                    drive(",\"orb\":1,\"top\":0.75,\"half\":1", 1, 20);
                    const double z = fromCar().z;
                    least = std::min(least, z), up += std::max(z - was, 0.0), down += std::max(was - z, 0.0), was = z;
                }
                printf("     the weapon away (aimed%s): the camera from %.2f m to %.2f, the least %.2f\n", aims, from, rest, least);
                CHECK(least > std::min(from, rest) - 0.06 && std::min(up, down) < 0.06, "the weapon put away: the camera doesn't sink and come back up");
            }
            drive(",\"orb\":1,\"sx\":-1", 30);
            rule(0, 0, ",\"orb\":1,\"sx\":-1"), frame();
            for (int i = 0; i < 12; i++) frame();
            const double let = looks();
            for (int i = 0; i < 6; i++) frame();
            CHECK(std::fabs(std::remainder(looks() - let, 2 * kPi)) * kRad < 3, "the mod silent: the stick counts as let go");
            settle(0);
            {   // on a steep hill, all the way round and up and down: never in the road, never in the car
                bool road = true, clear = true;
                grade = 0.6;
                for (const char* aim : {"1", "2"})
                    for (int i = 0; i < 700; i++) {
                        char more[128];
                        snprintf(more, sizeof more, ",\"orb\":%s,\"top\":0.75,\"half\":1,\"sx\":1,\"sy\":%d", aim, i < 350 ? 1 : -1);
                        drive(more, 1);
                        const neckfx::Vec c = fromCar();
                        road = road && c.z - 0.6f * c.x > 0.05f;
                        clear = clear && (std::hypot(c.x, c.y) > 2.4f || c.z > 0.75f);
                    }
                CHECK(road, "on a hill, turned all the way round: over the road");
                CHECK(clear, "and not in the car");
                grade = 0;
            }
            settle(0);
            rule(0, 0, ",\"orb\":9,\"sx\":7,\"oyaw\":1e9,\"ozoom\":0,\"owait\":2");
            CHECK(g_chaseView.orbit == orbitfx::AIM && g_chaseView.sx == 1 && g_chaseView.orb.yaw == 500 && g_chaseView.orb.zoom == 0.4f &&
                  g_chaseView.orb.wait == 2 && g_chaseView.orb.pitch == orbitfx::Tune().pitch, "its words are held to what makes sense");
            settle(0);
        }
        {   // a weapon out behind an aircraft (aimAir): the game's own follow camera, turned
            constexpr double kPi = 3.14159265358979323846;
            g_chaser = Chaser(), chase("{\"on\":0}"), g_chaseCar.store(nullptr), d.ms += 2000;
            const auto looks = [&] { const Pose p = followPose(); return std::atan2(double(p.forward.y), double(p.forward.x)); };
            double jolt = 0;
            const auto fly = [&](const char* more, int n, double v, double turn = 0, double high = 100) {
                for (int i = 0; i < n; i++) {
                    const Pose was = followPose();
                    char word[200];
                    snprintf(word, sizeof word, "{\"air\":1,\"top\":1.5,\"high\":%g%s}", high, more ? more : ",\"orb\":0");
                    if (more || i == 0) onAim("viceunleashed:aim", word, nullptr);
                    d.frame(v, 0, turn), gameFollow(d);
                    g_testNow += 16, chaseTick(car, true, g_testNow), airAimTick(car, true, g_testNow), aimTick(g_testNow);
                    finalizeAt(kFollowCallA);
                    jolt = std::max(jolt, std::acos(std::min(1.0, double(neckfx::dot(was.forward.vec(), followPose().forward.vec())))) * kRad);
                }
            };
            fly(nullptr, 5, 40);
            Pose own = followPose();
            gameFollow(d);
            CHECK(same(own, followPose()), "flying, no weapon: the game's camera to the last bit");
            jolt = 0;
            fly(",\"orb\":2", 120, 40);
            CHECK(std::fabs(std::remainder(looks() - noseYaw(d), 2 * kPi)) < 0.01 && fromCar().z > 2, "a weapon out: over the aircraft, along its nose");
            fly(",\"orb\":2,\"sx\":1", 120, 40);
            CHECK(std::remainder(looks() - noseYaw(d), 2 * kPi) < -1.5 || std::remainder(looks() - noseYaw(d), 2 * kPi) > 0, "the stick: round it");
            fly(",\"orb\":3", 20, 40, 30);
            const double aimed = looks();
            fly(",\"orb\":3", 120, 40, 30);
            CHECK(std::fabs(std::remainder(looks() - aimed, 2 * kPi)) * kRad < 0.1, "firing in a turn: the aim stands still");
            fly(",\"orb\":2,\"sy\":1", 200, 0, 0, 2);
            CHECK(fromCar().z > -0.81f, "low over the ground: the camera stays over it");
            fly(nullptr, 300, 0);
            own = followPose();
            gameFollow(d);
            CHECK(same(own, followPose()) && !g_airAim.in, "away: the game's own again to the last bit");
            CHECK(jolt < 5, "no frame jumps");
            printf("     behind an aircraft: the most in one frame %.2f degrees\n", jolt);
            onAim("viceunleashed:aim", "{\"orb\":0}", nullptr), g_airCar.store(nullptr);
            g_chaser = Chaser();
            settle(0);
        }
        // the game paused: its clock stands, the view stays
        for (int i = 0; i < 120; i++) rule(0, 20), frame(20, 30, 0);
        const double held = turned();
        for (int i = 0; i < 30; i++) rule(0, 20), gameFollow(d), tick(), finalizeAt(kFollowCallA);
        CHECK(held > 3 && std::fabs(turned() - held) < 1e-3, "paused in a slide: the view as it was");
        // it begins where the mod's own swing is
        g_chaser = Chaser();
        modYaw = 20 / kRad;
        rule(0, 20), frame(20);
        CHECK(std::fabs(std::remainder(g_chaser.rule.yaw() - (noseYaw(d) + modYaw), 6.283185307179586)) < 1e-4,
              "the first frame: the rule begins where the mod's own swing is");
        // the mod began its swing anew (the car put back on the road): at once behind where the mod has it
        modYaw = 0;
        for (int i = 0; i < 240; i++) rule(0, 20), frame(20, 30, 0);
        CHECK(turned() > 20, "(swung into a slide)");
        anew++;
        rule(0, 20), frame(20);
        CHECK(ours(noseYaw(d)), "the mod's swing begun anew: the view is where the mod has it, at once");
        // the mod silent while the view is eased back to the game's camera: the rule goes on by itself
        for (int i = 0; i < 12; i++) frame(20, 30, 0);
        CHECK(g_chaser.rule.begun() && std::isfinite(g_chaser.rule.yaw()), "(the mod silent for a fifth of a second: the rule goes on)");
        // not asked for: the mod's own yaw, as the first one camera had it
        chaseYaw(noseYaw(d) + 40 / kRad);
        frame(20);
        CHECK(ours(noseYaw(d) + 40 / kRad) && !g_chaser.rule.begun(), "no \"rule\" in the mod's word: the mod's own yaw");
        chase("{\"on\":1,\"yaw\":0,\"rule\":1,\"lag\":999,\"swing\":7,\"dead\":-1,\"din\":0,\"far\":9,\"tvx\":1e9,\"anew\":-5}");
        CHECK(g_chaseView.rule && g_chaseView.set.lag == 40 && g_chaseView.set.swing == 1.5f && g_chaseView.set.dead == 0 &&
              g_chaseView.set.deadIn == 0.05f && std::fabs(g_chaseView.set.farthest - 3.1416f) < 1e-6f && g_chaseView.tvx == 200 &&
              g_chaseView.anew == 0, "its values out of range are held to it");
        // a word with "part" changes what moves and nothing else
        chase("{\"on\":1,\"yaw\":0.5,\"rule\":1,\"dist\":7,\"height\":2,\"fov\":70,\"looks\":0.3,\"lag\":6}");
        chase("{\"on\":1,\"part\":1,\"yaw\":0.25,\"rate\":1,\"look\":0.1,\"anew\":3,\"gx\":0,\"gy\":0,\"tvx\":4,\"tvy\":5}");
        CHECK(g_chaseView.on && g_chaseView.rule && g_chaseView.dist == 7 && g_chaseView.height == 2 &&
              g_chaseView.lens == 70 && g_chaseView.looks == 0.3f && g_chaseView.set.lag == 6 &&
              g_chaseView.yaw == 0.25f && g_chaseView.rate == 1 && g_chaseView.look == 0.1f && g_chaseView.anew == 3 &&
              g_chaseView.tvx == 4 && g_chaseView.tvy == 5, "a word with part: what moves is new, the rest is kept");
        chase("{\"on\":1,\"part\":1,\"yaw\":nan}");
        CHECK(!g_chaseView.on, "a part whose yaw is no number: off for that word");
        chase("{\"on\":1,\"part\":1,\"yaw\":0.5}");
        CHECK(g_chaseView.on && g_chaseView.yaw == 0.5f && g_chaseView.dist == 7, "and on again with the next");
        chase("{\"on\":0}");
        chase("{\"on\":1,\"part\":1,\"yaw\":0.25}");
        CHECK(!g_chaseView.on, "part of a word with no whole one before it: left alone");
        chase("{\"on\":1,\"yaw\":0,\"rule\":1}");
        const chasefx::Settings built;
        CHECK(g_chaseView.set.swing == built.swing && g_chaseView.set.lag == built.lag && g_chaseView.set.dead == built.dead &&
              g_chaseView.set.farthest == built.farthest, "and the ones not said are main.lua's as built");
        CHECK(has(g_helloJson, "\"rule\":true"), "the hello says the plugin can");
    }
    // the look by itself (chasefx.h)
    {
        chasefx::Look l;
        const float dt = 1 / 60.f, pi = chasefx::kPi;
        CHECK(l.at() == 0 && l.step(pi, 0, dt) == chasefx::wrap(pi) && l.step(0.5f, 0.01f, dt) == 0.5f,
              "no time for the swing (0, or under a fiftieth of a second): there at once");
        l.set(0);
        const float one = l.step(pi, 0.3f, dt);
        CHECK(one > 0.01f && one < 0.15f && l.step(pi, 0.3f, 0) == one && l.step(pi, 0.3f, 5) == one && l.step(pi, 0.3f, NAN) == one,
              "a frame of no length, of five seconds or of no number: the look as it was");
        CHECK(std::isfinite(l.step(NAN, 0.3f, dt)) && std::isfinite(l.step(pi, NAN, dt)), "no number for the look or its time: still a number");
        // straight on with no lean: counter-clockwise; with a lean the other way: clockwise
        l.set(0);
        const float ccw = l.step(pi, 0.3f, dt, 0);
        l.set(0);
        const float cw = l.step(pi, 0.3f, dt, -0.2f);
        CHECK(ccw > 0 && cw < 0 && std::fabs(ccw + cw) < 1e-6f, "straight across with nothing else to go by: by the lean");
        // a second of a quarter-second swing at 240 frames a second: never past the look, and there in the end
        l.set(0);
        bool within = true;
        for (int i = 0; i < 240; i++) within = within && l.step(pi / 2, 0.25f, 1 / 240.f) <= pi / 2 + 1e-5f;
        CHECK(within && l.at() == pi / 2, "from rest it never swings past the look, and ends exactly on it");
        // the soft one (the look behind): the same, and as far at any number of frames a second; its turning sets off from
        // nothing, and so does how that changes
        {
            bool never = true, ends = true, alike = true, gentle = true;
            for (const float seconds : {0.05f, 0.3f, 0.5f, 0.9625f, 1.6f, 3.f}) {
                float half[3] = {};
                int n = 0;
                for (const int fps : {24, 60, 240}) {
                    l.set(0);
                    const float d = 1 / float(fps);
                    float was = 0, rate = 0, most = 0;
                    const int frames = int(std::lround(seconds * float(fps) * 4));
                    for (int i = 0; i < std::max(frames, 24); i++) {
                        const float at = l.step(2.5f, seconds, d, 0, true), now = (at - was) / d;
                        never = never && at <= 2.5f + 1e-5f && at >= was - 1e-5f;
                        if (at < 2.499f) most = std::max(most, std::fabs(now - rate));  // (the last thousandth is no matter)
                        was = at, rate = now;
                        if (std::fabs(float(i + 1) * d - seconds / 2) < 1e-4f) half[n] = at;
                    }
                    ends = ends && l.at() == 2.5f;
                    // (its pace goes up to 1.7 times the way over the time; a frame's share of that, and no more)
                    gentle = gentle && (fps != 240 || seconds < 0.3f || most < 2.5f * 30 / (seconds * seconds) * d);
                    n++;
                }
                if (seconds == 0.5f || seconds == 3.f) alike = alike && std::fabs(half[0] - half[1]) < 2e-3f && std::fabs(half[2] - half[1]) < 2e-3f && half[1] > 1;
            }
            CHECK(never && ends, "soft: from rest it never goes back nor past the look, at any pace and any number of frames a second, and ends exactly on it");
            CHECK(alike, "and is as far after the same time at 24, 60 and 240 frames a second");
            CHECK(gentle, "its turning never changes at a stroke");
            l.set(0);
            const float longOne = l.step(2.5f, 0.5f, 0.25f, 0, true);
            CHECK(longOne > 0.8f && longOne < 2.5f && l.step(2.5f, 0.5f, 0, 0, true) == longOne && l.step(2.5f, 0.5f, 7, 0, true) == longOne,
                  "one long frame: on the way, not past it; one of no length or of seven seconds: as it was");
            // from the quick one into the soft one and back in the middle of a swing: no jump
            l.set(0);
            float was = 0, rate = 0, jerk = 0;
            for (int i = 0; i < 200; i++) {
                const float at = l.step(2.5f, 0.6f, dt, 0, i / 7 % 2), now = (at - was) / dt;
                if (i) jerk = std::max(jerk, std::fabs(now - rate));
                never = never && at <= 2.7f, was = at, rate = now;
            }
            CHECK(never && jerk < 4 && l.at() == 2.5f, words("soft and not in turns, seven frames each: its pace never changes by more than %.1f radians a second a frame", double(jerk)));
        }
        // one long frame (a quarter of a second) can't overshoot either
        l.set(0);
        const float lump = l.step(pi / 2, 0.3f, 0.25f);
        CHECK(lump > 1.2f && lump <= pi / 2, "one long frame: most of the way, not past it");
        // round and round: the look stays within half a turn each way
        l.set(0);
        bool held = true;
        const float asks[] = {pi / 2, pi, -pi / 2, 0, -pi / 2, -pi, pi / 2, pi, 0};
        for (float to : asks)
            for (int i = 0; i < 90; i++) held = held && std::fabs(l.step(to, 0.3f, dt)) <= pi + 2e-3f;
        CHECK(held && l.at() == 0, "looks round and round: the angle stays within half a turn, and ends on none");
    }
    // the rule by itself (chasefx.h): the car's travel
    {
        const chasefx::Settings set;
        const float dt = 1 / 30.f;
        // begun with no travel known, the car already at 250 km/h: the swing is there within a few frames
        chasefx::Rule r;
        r.start(0);
        float yaw = 0;
        for (int i = 0; i < 90; i++) yaw = r.step(0, 70 * dt * std::cos(0.5f), 70 * dt * std::sin(0.5f), dt, set);
        CHECK(std::fabs(yaw - 0.45f) < 0.01f, "begun at 250 km/h with no travel known: the view swings into the slide all the same");
        // the travel known as none (a respawn), the car rolling fast: the same
        r.start(0, true, 0, 0);
        for (int i = 0; i < 90; i++) yaw = r.step(0, 70 * dt * std::cos(0.5f), 70 * dt * std::sin(0.5f), dt, set);
        CHECK(std::fabs(yaw - 0.45f) < 0.01f, "nor does a travel of nothing at 250 km/h keep the swing away");
        // one frame's jump (the car put somewhere else: further than a quarter of a second's travel, as main.lua has
        // it) is no travel: the view stays
        bool still = true;
        for (float jump : {6.4f, 30.f, 500.f}) {
            r.start(0, true, 20, 0);
            for (int i = 0; i < 60; i++) yaw = r.step(0, 20 * dt, 0, dt, set);
            still = still && std::fabs(yaw) < 1e-4f;
            yaw = r.step(0, 20 * dt, jump, dt, set);
            for (int i = 0; i < 30; i++) yaw = r.step(0, 20 * dt, 0, dt, set), still = still && std::fabs(yaw) < 1e-4f;
        }
        CHECK(still, "the car put 6, 30 or 500 m aside in one frame: nothing swings");
        // a frame of no length, or of nonsense: the view as it was
        const float was = r.yaw();
        CHECK(r.step(0.3f, 1, 1, 0, set) == was && r.step(NAN, 1, 1, dt, set) == was && r.step(0.3f, 1, 1, 5, set) == was &&
              std::isfinite(r.step(0, NAN, 0, dt, set)), "a frame of no length, or with no number in it, changes nothing");
    }
    // His report (Dec 23, 2:49 AM): "with the frame by frame chase cam, I lose about 20 FPS". ViceHook's guarded read
    // asks Windows about the pages on every call; six of them on every frame were the loss. A place that reads asks
    // once, then reads what is there.
    {
        static uint8_t pages[3 * 4096];
        uint64_t cell = 0x1122334455667788ull, got = 0;
        Peek k;
        g_asks = 0;
        CHECK(peek(k, &cell, &got, 8) && got == cell && g_asks == 1, "the first read at a place asks ViceHook");
        cell = 7;
        bool read = true;
        for (int i = 0; i < 100; i++) g_testNow += 16, read = read && peek(k, &cell, &got, 8);
        CHECK(read && got == 7 && g_asks == 1, "the next ones, 1.6 s of frames, read what is there now and ask nothing");
        g_testNow += kPeekMs + 8 * kPeekApart;
        CHECK(peek(k, &cell, &got, 8) && g_asks == 2, "asked again once two seconds or so have gone");
        CHECK(peek(k, &cell, &got, 8) && g_asks == 2, "and then not again");
        memset(pages, 0x5A, sizeof(pages));
        CHECK(peek(k, pages + 100, &got, 8) && g_asks == 3 && got == 0x5A5A5A5A5A5A5A5Aull, "the block on another page: asked");
        CHECK(peek(k, pages + 200, &got, 8) && g_asks == 3, "elsewhere on the same page: not asked");
        const size_t edge = 4096 - (reinterpret_cast<uintptr_t>(pages) & 4095);  // the first byte of the buffer's next page
        CHECK(peek(k, pages + edge - 4, &got, 8) && g_asks == 4, "a block that ends on the next page: asked");
        CHECK(peek(k, pages + edge - 2, &got, 8) && g_asks == 4, "(the same two pages: not asked)");
        CHECK(peek(k, pages + edge, &got, 8) && g_asks == 5, "(the second of them alone: asked)");
        g_refuseRead = true;
        g_testNow += kPeekMs + 8 * kPeekApart;
        got = 1;
        CHECK(!peek(k, pages + edge, &got, 8) && got == 1 && g_asks == 6, "memory that has gone: found when asked again, nothing read");
        g_refuseRead = false;
        CHECK(peek(k, pages + edge, &got, 8) && g_asks == 7 && peek(k, pages + edge, &got, 8) && g_asks == 7,
              "and what was known about the place is forgotten: asked anew, once");
        CHECK(!peek(k, nullptr, &got, 8) && !peek(k, reinterpret_cast<void*>(0x4000), &got, 8) && !peek(k, &cell, &got, 0) &&
              !peek(k, reinterpret_cast<void*>(~uintptr_t(3)), &got, 8) && g_asks == 7,
              "no address, a small one, no length, or one past the end of memory: no, and nothing read");

        // Windows' quick question about the pages says yes: read, and ViceHook isn't asked at all
        pPages = fakePages;
        {
            Peek q;
            g_quick = QUICK_YES, g_quickCalls = 0, g_asks = 0;
            cell = 9, read = true;
            for (int i = 0; i < 100; i++) g_testNow += 16, read = read && peek(q, &cell, &got, 8);
            CHECK(read && got == 9 && g_asks == 0 && g_quickCalls == 100 && g_quickPages == 1,
                  "Windows says the page is there: read on each of 100 frames, its one page asked about, ViceHook never");
            CHECK(peek(q, pages + edge - 4, &got, 8) && g_quickPages == 2 && g_asks == 0, "a block over two pages: both asked about");
            g_quickBad = 1;
            CHECK(peek(q, pages + edge - 4, &got, 8) && g_asks == 1, "the second of them not there for Windows: ViceHook is asked");
            g_quickBad = -1;
            bool longWay = true;
            for (Quick how : {QUICK_LARGE, QUICK_AWAY, QUICK_NOACCESS, QUICK_GUARD, QUICK_BAD, QUICK_FAILS}) {
                Peek z;
                g_quick = how, g_asks = 0;
                longWay = longWay && peek(z, &cell, &got, 8) && g_asks == 1 && peek(z, &cell, &got, 8) && g_asks == 1;
            }
            CHECK(longWay, "a large page, a page not touched, no access, a guard page, a bad page, the question failing: "
                           "ViceHook is asked, once, and its yes stands");
            Peek z;
            g_quick = QUICK_AWAY, g_refuseRead = true, got = 3;
            CHECK(!peek(z, &cell, &got, 8) && got == 3, "neither says yes: nothing is read");
            g_refuseRead = false, g_quick = QUICK_YES;
        }
        pPages = nullptr;

        // the one camera's own frames, the long way (a Windows without the quick question)
        int placed = 0, askedIn = 0;  // frames the one camera placed, and frames with a guarded read in them
        const auto drive = [&](int frames) {
            for (int i = 0; i < frames; i++) {
                const int before = g_asks;
                chaseYaw(noseYaw(d)), frame(10);
                placed += g_chaseWroteAt.load() == g_testNow, askedIn += g_asks > before;
            }
        };
        drive(40);
        placed = 0, g_asks = 0;
        drive(60);
        CHECK(placed == 60, "(the one camera places every frame)");
        CHECK(g_asks == 0, "a second of the one camera's frames: the game's memory isn't asked about once");
        g_asks = 0;
        drive(600);  // 9.6 s
        CHECK(g_asks >= 15 && g_asks <= 30, "ten seconds of them: each of its five places asks every two seconds or so");
        // the same frames by the guarded read alone would have asked six times on each
        // the script thread holds (the pause menu, the map): nobody says that the car is still there
        drive(2);
        g_asks = 0;
        g_testNow += kVouchMs + 1;
        int asked = 0;
        for (int i = 0; i < 8; i++) {
            const int before = g_asks;
            d.frame(10, 0, 0), gameFollow(d), finalizeAt(kFollowCallA);
            asked += g_asks > before;
        }
        CHECK(asked == 8, "the script thread silent: the car is asked about on every frame of the camera, as before");
        drive(3);
        askedIn = 0;
        drive(30);
        CHECK(askedIn <= 5, "it runs again: read as it is again (at most each place's own asking in half a second)");

        // and the quick way, as on his PC: ViceHook isn't asked on any frame, whatever the script thread does
        pPages = fakePages;
        g_testNow += 2 * kPeekMs + 16 * kPeekApart;  // (the long way's answers have run out)
        drive(5);
        g_asks = 0, g_quickCalls = 0, placed = 0;
        drive(600);
        CHECK(placed == 600 && g_asks == 0, "ten seconds of the one camera's frames with Windows' quick answer: ViceHook not asked once");
        CHECK(g_quickCalls >= 600 * 3 && g_quickCalls <= 600 * 7, "(a few quick questions a frame: the camera's three places, the script's two)");
        g_testNow += kVouchMs + 1;
        for (int i = 0; i < 8; i++) d.frame(10, 0, 0), gameFollow(d), finalizeAt(kFollowCallA);
        CHECK(g_asks == 0, "the script thread silent: the car's page is asked of Windows on every frame all the same");
        g_quick = QUICK_LARGE;  // the game's memory on large pages: the long way, and its answers stand
        drive(40);
        g_asks = 0;
        drive(60);
        CHECK(g_asks == 0, "large pages: asked of ViceHook once at each place, then a second of frames without it");
        g_quick = QUICK_YES;
        drive(3);

        // what it took, for the developer's meter alone
        g_spentSaid = 0;
        for (int i = 0; i < 130; i++) drive(1), spentTick(g_testNow);
        CHECK(g_spentSaid == 0, "nobody asked what the plugin's work takes: nothing is said");
        for (int i = 0; i < 200; i++) {
            if (i % 60 == 0) onMeter("viceunleashed:meter", "{\"on\":1}", nullptr);
            drive(1), g_spentScript.add(perfNow() - perfNow()), spentTick(g_testNow);
        }
        CHECK(g_spentSaid == 2 || g_spentSaid == 3, "the meter asks: said once a second (the first, of the time before, is left out)");
        CHECK(has(g_spentJson, "\"cam\":") && has(g_spentJson, "\"camMost\":") && has(g_spentJson, "\"tick\":") &&
              has(g_spentJson, "\"guard\":") && has(g_spentJson, "\"guardN\":") && has(g_spentJson, "\"lensN\":") &&
              has(g_spentJson, "\"quick\":") && has(g_spentJson, "\"quickMost\":") && strlen(g_spentJson) < 399,
              "the camera's frame, the script's tick, the guarded reads, the quick questions and the lens are in it");
        CHECK(field(g_spentJson, "quickN", 0) >= 60 * 3 && field(g_spentJson, "guardN", -1) == 0,
              "a second's quick questions are counted, and no guarded read");
        const double camN = field(g_spentJson, "camN", 0), tickN = field(g_spentJson, "tickN", 0);
        CHECK(camN >= 55 && camN <= 70 && tickN >= 55 && tickN <= 70, "a second's worth of each: about sixty");
        CHECK(field(g_spentJson, "cam", -1) >= 0 && field(g_spentJson, "cam", -1) < 200 &&
              field(g_spentJson, "camMost", -1) >= field(g_spentJson, "cam", 0), "in microseconds: an average and the most");
        const int said = g_spentSaid;
        g_testNow += 3100;
        for (int i = 0; i < 130; i++) drive(1), spentTick(g_testNow);
        CHECK(g_spentSaid == said, "the meter gone for three seconds: nothing more is said");
    }
    // ---- the camera keeps out of the world (roomfx.h; room_test.cpp has the rule itself)
    {
        pRaycast = fakeRaycast, pInit = fakeInit, pPush = fakePush, pCall = fakeCall;
        g_solids.clear();
        d.head = 0;  // (the nose along +y: the camera is 5.5 m behind at -y, 1.6 m up, and looks at the car's middle 0.7 up)
        const char* const kWalls = ",\"walls\":1,\"top\":0.9";
        const auto go = [&](int frames, const char* more, double v = 0) {
            for (int i = 0; i < frames; i++) chaseYaw(noseYaw(d), 0, more), frame(v);
        };
        const auto solid = [&](float x0, float y0, float z0, float x1, float y1, float z1, Ent who = Ent{}) {
            g_solids.push_back({{float(d.x) + x0, float(d.y) + y0, float(d.z) + z0},
                                {float(d.x) + x1, float(d.y) + y1, float(d.z) + z1}, who, true});
        };
        sayHello();
        CHECK(has(g_helloJson, "\"walls\":true"), "the hello says the camera can keep out of the world");
        go(60, "");
        const Pose plain = followPose();
        g_rays = 0;
        go(60, "");
        CHECK(g_rays == 0 && same(plain, followPose()), "not asked for: no ray is cast, and the camera is where it was");
        // asked for, with nothing in the way
        go(120, kWalls);
        CHECK(g_rays > 0 && g_rayIgnored == car, "asked for: the script's thread looks along the arm, through his own car");
        CHECK(same(plain, followPose()), "the open road: the camera is where the rule has it, to the last bit");
        g_rays = 0;
        go(120, kWalls);
        CHECK(g_rays <= 30 * 2 + 8, "standing: a look on every fourth tick, about two rays each");
        g_rays = 0;
        go(120, kWalls, 20);
        CHECK(g_rays >= 240 && g_rays <= 240 + 24, "driving: a look on every tick, a little over two rays each");
        go(30, kWalls);
        const Pose open = followPose();  // (he drove on: the rule's own place here)
        go(30, "");
        CHECK(same(open, followPose()), "(the same place with the look for walls off)");
        go(30, kWalls);
        // a wall 3 m behind the car
        solid(-50, -60, -5, 50, -3, 60);
        float most = 0, was = fromCar().y;
        for (int i = 0; i < 90; i++) {
            go(1, kWalls);
            most = std::max(most, std::fabs(fromCar().y - was)), was = fromCar().y;
        }
        neckfx::Vec at = fromCar();
        Pose in = followPose();
        CHECK(std::fabs(at.y + 2.65f) < 0.02f && std::fabs(at.x) < 0.01f && std::fabs(at.z - 1.6f) < 0.01f,
              "a wall 3 m behind the car: the camera is 0.35 m in front of it, at its own height");
        CHECK(most < 0.7f, "it came in over a few frames, not in one");
        CHECK(in.forward.z < -0.2f && in.forward.z > -0.3f && std::fabs(in.forward.x) < 0.01f && std::fabs(in.right.z) < 0.001f,
              "it looks on past the car's middle, a little further down, level");
        // a wall right behind the car's middle: over the roof, and not looking straight down
        g_solids.clear();
        solid(-50, -60, -5, 50, -0.2f, 60);
        go(120, kWalls);
        at = fromCar(), in = followPose();
        CHECK(std::fabs(at.y) < 0.02f && std::fabs(at.z - 1.6f) < 0.01f && in.forward.z > -0.6f && in.forward.y > 0.8f,
              "a wall at the car's middle: the camera is over the roof and looks ahead");
        // the wall goes
        g_solids.clear();
        most = 0, was = fromCar().y;
        for (int i = 0; i < 240; i++) {
            go(1, kWalls);
            most = std::max(most, std::fabs(fromCar().y - was)), was = fromCar().y;
        }
        CHECK(same(open, followPose()), "the wall gone: back where the rule has it, to the last bit");
        CHECK(most < 0.2f, "and it went out gently");
        // people, a post, another car
        solid(-0.3f, -3.3f, -1, 0.3f, -2.7f, 2.5f, Ent{600, 1});
        g_nativeCalls = 0;
        go(120, kWalls);
        CHECK(same(open, followPose()) && g_nativeCalls > 0, "a person in the arm's way: the camera stays");
        CHECK(g_nativeCalls <= 2 * 120 / 60 + 6, "(what he is was asked of the game once every two seconds)");
        g_solids.clear();
        solid(-0.15f, -3.15f, -5, 0.15f, -2.85f, 9);
        go(120, kWalls);
        CHECK(same(open, followPose()), "a lamp post in the arm's way: the camera stays");
        g_solids.clear();
        solid(-1.2f, -9, -1, 1.2f, -3, 2.5f, Ent{500, 1});
        go(120, kWalls);
        CHECK(std::fabs(fromCar().y + 2.65f) < 0.02f, "a bus that stays behind him: the camera comes in front of it");
        // a low ceiling
        g_solids.clear();
        solid(-50, -50, 1.3f, 50, 50, 5);
        go(160, kWalls);
        at = fromCar();
        CHECK(std::fabs(at.z - 0.85f) < 0.02f && std::fabs(at.y + 5.5f) < 0.02f, "a ceiling under the camera's height: the camera is under it, as far back as ever");
        // the game doesn't run the rays
        g_rayAnswer = -1;
        go(240, kWalls);
        CHECK(std::fabs(fromCar().z - 0.85f) < 0.02f, "rays that stop running: what was known stands");
        g_solids.clear();
        g_rayAnswer = 1;
        go(240, kWalls);
        CHECK(same(open, followPose()), "(and the open road again)");
        // switched off with a wall there: out again
        solid(-50, -60, -5, 50, -3, 60);
        go(120, kWalls);
        go(240, "");
        CHECK(same(open, followPose()), "switched off in the menu with a wall there: the camera goes back out to where the rule has it");
        go(120, kWalls);
        // parked at that wall, out of the car, and driving again where nothing is: what the script found last was for
        // the drive before, and the camera doesn't set off for it
        {
            const bool wasIn = !g_chaser.fit.whole();
            tick();  // (the script's last look comes after the camera's last frame: it has seen that arm already)
            for (int i = 0; i < 30; i++) tick(false), finalizeAt(kFollowCallA);
            g_solids.clear();
            bool whole = true;
            for (int i = 0; i < 40; i++) go(1, kWalls), whole = whole && g_chaser.fit.whole();
            CHECK(wasIn && whole, "out of the car at a wall, and driving again where nothing is: the camera doesn't come in for where it was");
            go(120, kWalls);
            CHECK(same(open, followPose()), "(the rule's own place again, to the last bit)");
            solid(-50, -60, -5, 50, -3, 60);
            go(120, kWalls);
            CHECK(!g_chaser.fit.whole() && std::fabs(fromCar().y + 2.65f) < 0.02f, "(and it comes in for a wall that is there now)");
        }
        // the log, as he gets out
        g_logged[0] = 0;
        tick(false);
        CHECK(has(g_logged, "the drift camera and the world: ") && has(g_logged, " looks of ") && has(g_logged, "the map ") &&
              has(g_logged, "the way to where its end will be was looked along on ") && has(g_logged, "the camera was in on "),
              "getting out: the log says what was in the way and what it cost");
        printf("     %s", strstr(g_logged, "the drift camera and the world"));
        for (int i = 0; i < 20; i++) tick();
        // a hedge 3 m behind the car. Which of the game's kinds of thing a ray meets isn't measured in this game, so
        // every kind is asked for and the hedge is a wall like any other; but the log learns what it is
        g_solids.clear();
        go(240, kWalls);
        g_solids.push_back({{float(d.x) - 50, float(d.y) - 60, float(d.z) - 5}, {float(d.x) + 50, float(d.y) - 3, float(d.z) + 60}, Ent{}, true, true});
        g_raysOfAll = g_raysOfSome = 0;
        go(240, kWalls);
        CHECK(std::fabs(fromCar().y + 2.65f) < 0.02f && g_raysOfAll > 100, "a hedge behind the car, every kind of thing asked for: the camera comes in for it");
        CHECK(g_raysOfSome > 0 && g_raysOfSome <= g_raysOfAll / 8 + 1 && g_rayIgnored == car,
              "every eighth ray that met the map is cast once more without the plants' bit");
        g_logged[0] = 0;
        tick(false);
        {
            unsigned tried = 0, past = 0;
            const char* at = strstr(g_logged, "; of ");
            CHECK(at && sscanf(at, "; of %u rays that met the map and were cast again without the game's bit 256 (the plants, in the games before), %u went on past it", &tried, &past) == 2 &&
                  tried > 0 && past == tried, "and the log says that those went on past it: it is a plant");
        }
        for (int i = 0; i < 20; i++) tick();
        // so the mod can leave the plants out, while the game runs
        onSmooth("viceunleashed:smooth", "{\"s\":0.45,\"walls\":1,\"kinds\":4294967039}", nullptr);
        g_raysOfAll = g_raysOfSome = 0;
        go(300, kWalls);
        CHECK(same(open, followPose()) && g_raysOfAll == 0 && g_raysOfSome > 0 && g_rayKinds == ~0x100,
              "the mod leaves the plants' bit out: the camera goes through the hedge, and no ray is cast twice");
        g_solids.clear();
        solid(-50, -60, -5, 50, -3, 60);
        go(120, kWalls);
        CHECK(std::fabs(fromCar().y + 2.65f) < 0.02f, "(a wall is still a wall)");
        // and say how far the camera stays off a wall, and how fast it goes
        onSmooth("viceunleashed:smooth", "{\"s\":0.45,\"walls\":1,\"skin\":0.8}", nullptr);
        go(120, kWalls);
        CHECK(std::fabs(fromCar().y + 2.2f) < 0.02f && g_rayKinds == -1, "the mod says 0.8 m off a wall: the camera is 0.8 m in front of it");
        g_solids.clear();
        onSmooth("viceunleashed:smooth", "{\"s\":0.45,\"walls\":1,\"thold\":0,\"tout\":0.2}", nullptr);
        int frames = 0;
        while (!g_chaser.fit.whole() && frames < 400) go(1, kWalls), frames++;
        CHECK(frames > 5 && frames < 40, "the mod says no wait and 0.2 s out: the camera is out again a moment after the wall went");
        printf("     (%d frames)\n", frames);
        onSmooth("viceunleashed:smooth", "{\"s\":0.45,\"walls\":1}", nullptr);
        go(60, kWalls);
        CHECK(same(open, followPose()) && g_chaseTune.plain(), "(and as built again)");
        tick(false);
        for (int i = 0; i < 20; i++) tick();
        // a ViceHook without a ray
        pRaycast = nullptr;
        g_solids.clear();
        solid(-50, -60, -5, 50, -3, 60);
        sayHello();
        go(240, kWalls);
        CHECK(has(g_helloJson, "\"walls\":false") && same(open, followPose()), "a ViceHook without a ray: the hello says so, and the camera is the rule's");
        g_solids.clear();
        pInit = nullptr, pPush = nullptr, pCall = nullptr;
    }
    // a reload: everything as the game had it
    onUnload();
    CHECK(untouched() && !g_chaseIn && !g_lensIn && g_chaseCar.load() == nullptr, "unload: both calls and the lens as the game has them");
    finalizeAt(kFollowCallA);
    CHECK(passedOnAt(kFollowCallA) && lensOf(50) == 50, "and they go straight to the game's own code");
    CHECK(fresh() == nullptr && g_chaseIn, "hooked again after a reload");
    const int32_t later = 0x4321;
    memcpy(a + 1, &later, 4);  // another mod took one after us
    unhookChase();
    CHECK(memcmp(a + 1, &later, 4) == 0 && memcmp(cleanB, b - 3, 16) == 0 && memcmp(cleanL, lens - 3, 16) == 0,
          "someone else's call is left as it is, ours are put back");
    unhookChase();
    CHECK(true, "a second unhook is harmless");
}

// ---- the pause menu and the map: their buttons held back until the mod's picture is off the screen

static char g_holdJson[64];
static int g_holds;
static void shown(int on) { onShown("viceunleashed:shown", on ? "{\"on\":1}" : "{\"on\":0}", nullptr); }
static BOOL holdEmit(const char* name, const char* json) {
    if (strcmp(name, "viceunleashed:hold") == 0) g_holds++, snprintf(g_holdJson, sizeof(g_holdJson), "%s", json);
    return TRUE;
}

static void gateTests(bool (*button)(void*, int)) {
    constexpr int kOptions = 6, kShare = 4, kTouch = 20, kCross = 0;
    const EventEmitFn emitWas = pEmit;
    pEmit = holdEmit;
    CHECK(tryHook() == HOOK_DONE, "hooked for the pause and map buttons");
    state("{\"cap\":0,\"hide\":0}");
    g_padUp = ~0u;
    for (int b : {kOptions, kShare, kTouch}) (void)button(nullptr, b);  // all up, known to the gate

    // nothing of the mod's on screen: the game gets the press at once
    g_padUp &= ~(1u << kOptions);
    CHECK(button(nullptr, kOptions) == true, "no picture up: Options is the game's at once");
    g_padUp |= 1u << kOptions;
    CHECK(button(nullptr, kOptions) == false, "and its release");

    // the mod has its panel up: the press is held back until the mod says the picture is gone
    shown(1);
    g_padUp &= ~(1u << kOptions);
    CHECK(button(nullptr, kOptions) == false, "a picture up: Options is held back from the game");
    CHECK(button(nullptr, kCross) == false, "(other buttons read as they are: Cross up)");
    gateTick();
    CHECK(g_holds == 1 && has(g_holdJson, "\"buttons\":64"), "the mod is told a press is held back");
    g_testNow += 20;
    shown(1);  // the mod's frame before it saw the press
    CHECK(button(nullptr, kOptions) == false, "still held back a frame later");
    g_testNow += 20;
    shown(0);  // the mod's picture is gone
    CHECK(button(nullptr, kOptions) == true, "the picture gone: the game gets the press");
    g_testNow += 200;
    CHECK(button(nullptr, kOptions) == true, "for as long as it is down");
    shown(1);  // (a picture again while the button is still down: no matter)
    CHECK(button(nullptr, kOptions) == true, "a button the game has is never taken away again");
    g_padUp |= 1u << kOptions;
    CHECK(button(nullptr, kOptions) == false, "and the game sees it let go");
    gateTick();
    CHECK(g_holds == 1, "told once for the one press");

    // a short tap, let go while it was held back: the game still gets a press of a tenth of a second
    shown(1);
    g_padUp &= ~(1u << kShare);
    CHECK(button(nullptr, kShare) == false, "Share (the map) is held back the same way");
    g_testNow += 15;
    g_padUp |= 1u << kShare;  // let go already
    CHECK(button(nullptr, kShare) == false, "let go while held back: nothing yet");
    g_testNow += 15;
    shown(0);
    CHECK(button(nullptr, kShare) == true, "the picture gone: the tap reaches the game");
    g_testNow += 60;
    CHECK(button(nullptr, kShare) == true, "it lasts long enough for the game to see");
    g_testNow += 50;
    CHECK(button(nullptr, kShare) == false, "and ends");
    CHECK(button(nullptr, kShare) == false, "once");

    // the mod doesn't answer (its frames stopped, or it is an older mod): never longer than a quarter of a second
    shown(1);
    g_padUp &= ~(1u << kTouch);
    CHECK(button(nullptr, kTouch) == false, "the touchpad is held back too");
    for (int i = 0; i < 12; i++) {
        g_testNow += 20;
        shown(1);
        CHECK(button(nullptr, kTouch) == false, "held back while the mod keeps its picture up");
    }
    g_testNow += 20;
    shown(1);
    CHECK(button(nullptr, kTouch) == true, "after a quarter of a second the game gets it anyway");
    g_padUp |= 1u << kTouch;
    CHECK(button(nullptr, kTouch) == false, "and its release");

    // the mod stopped talking with a picture up (the scripts held already): not held back
    shown(1);
    g_testNow += 401;
    g_padUp &= ~(1u << kOptions);
    CHECK(button(nullptr, kOptions) == true, "the mod silent for 0.4 s: Options is the game's at once");
    g_padUp |= 1u << kOptions;
    (void)button(nullptr, kOptions);

    // the press that closed the pause menu, still down when the mod draws again: it stays the game's
    g_padUp &= ~(1u << kOptions);
    CHECK(button(nullptr, kOptions) == true, "Options closes the pause menu (no picture up)");
    shown(1);
    for (int i = 0; i < 20; i++) {
        g_testNow += 20;
        shown(1);
        if (!button(nullptr, kOptions)) {
            CHECK(false, "a held button was taken from the game when the picture came back");
            break;
        }
    }
    CHECK(button(nullptr, kOptions) == true, "it stays down for the game until it is let go");
    g_padUp |= 1u << kOptions;
    CHECK(button(nullptr, kOptions) == false, "let go");
    g_padUp &= ~(1u << kOptions);
    CHECK(button(nullptr, kOptions) == false, "and the next press is held back again");
    shown(0);
    CHECK(button(nullptr, kOptions) == true, "until the picture is gone");
    g_padUp |= 1u << kOptions;
    (void)button(nullptr, kOptions);

    // a button the mod hides is hidden first; the others are never held back
    shown(1);
    state("{\"cap\":0,\"hide\":2}");
    g_padUp = 0;
    CHECK(button(nullptr, 1) == false && button(nullptr, kCross) == true && button(nullptr, 9) == true,
          "Circle hidden as before; Cross and L1 pass with a picture up");
    state("{\"cap\":0,\"hide\":0}");
    shown(0);
    for (int b : {kOptions, kShare, kTouch}) (void)button(nullptr, b);
    g_padUp = ~0u;
    for (int b : {kOptions, kShare, kTouch}) (void)button(nullptr, b);
    g_padUp = 0;
    pEmit = emitWas;
    unhook();
}

// ---- R3, which looks behind: each press and each letting go is handed on to the glide, as the game reads it

static void r3Tests(bool (*button)(void*, int)) {
    static int pads[2];
    void *const one = &pads[0], *const two = &pads[1];
    const auto down = [] { g_padUp &= ~(1u << kR3); };
    const auto up = [] { g_padUp |= 1u << kR3; };
    const auto said = [](int n, bool d, bool kept, bool inside) {
        return g_r3Said.n == n && g_r3Said.down == d && g_r3Said.kept == kept && g_r3Said.inside == inside;
    };
    CHECK(tryHook() == HOOK_DONE, "hooked for R3");
    state("{\"cap\":0,\"hide\":0}");
    g_padUp = ~0u, (void)button(one, kR3), g_r3Said = {};
    (void)button(one, kR3), (void)button(two, kR3), (void)button(one, 9);
    CHECK(g_r3Said.n == 0, "not pressed: nothing to hand on");
    down();
    CHECK(button(one, kR3) && said(1, true, false, false), "R3 down, and the game has it: handed on");
    for (int i = 0; i < 20; i++) g_testNow += 16, (void)button(one, kR3);
    CHECK(g_r3Said.n == 1, "once, for as long as it is held");
    up(), (void)button(two, kR3);
    CHECK(g_r3Said.n == 1, "another pad on which it isn't down says nothing about this one");
    (void)button(one, kR3), (void)button(one, kR3);
    CHECK(said(2, false, false, false), "let go of: handed on, once");
    // kept from the game: it is the drift camera that looks behind
    state("{\"cap\":0,\"hide\":256}");
    down();
    CHECK(!button(one, kR3) && said(3, true, true, false), "kept for the drift camera: handed on as kept");
    state("{\"cap\":0,\"hide\":0}"), up(), (void)button(one, kR3);
    CHECK(said(4, false, true, false), "and so is letting go of it, though nothing is kept any more by then");
    // from inside a vehicle
    static uint8_t inside[16];
    uint8_t* const was = g_neckCar.exchange(inside);
    down(), (void)button(one, kR3);
    CHECK(said(5, true, false, true), "in a view from inside: handed on as one");
    up(), (void)button(one, kR3);
    CHECK(said(6, false, false, true), "and let go of");
    g_neckCar.store(was);
    // two pads: the one it was pressed on counts, until it is no longer read
    down(), (void)button(one, kR3), (void)button(two, kR3);
    CHECK(g_r3Said.n == 7, "down on two pads: one press");
    g_testNow += 600, (void)button(two, kR3);
    CHECK(said(8, true, false, false), "the first pad taken away with R3 down: after half a second the other one counts");
    up(), (void)button(two, kR3);
    CHECK(said(9, false, false, false), "and its letting go");
    (void)button(one, kR3);
    CHECK(g_r3Said.n == 9, "the first pad back, R3 up: nothing");
    down(), (void)button(nullptr, kR3), (void)button(nullptr, kR3), up(), (void)button(nullptr, kR3);
    CHECK(true, "no pad at all is no trouble");
    g_padUp = 0;
    unhook();
}

// ---- the menu's pair pressed at once: the arrow held back until R1 is there or its time is over

static void pairTests(bool (*button)(void*, int)) {
    constexpr int kUp = 11, kR1 = 10;
    const char* const armed = "{\"cap\":0,\"hide\":0,\"wait\":2048,\"with\":1024}";
    const auto down = [](int b) { g_padUp &= ~(1u << b); };
    const auto up = [](int b) { g_padUp |= 1u << b; };
    const auto wait = [&](int ms) { g_testNow += ms, state(armed); };
    CHECK(tryHook() == HOOK_DONE, "hooked for the menu's pair");
    g_padUp = ~0u;
    state("{\"cap\":0,\"hide\":0}");
    CHECK(!button(nullptr, kUp), "the arrow up");
    down(kUp);
    CHECK(button(nullptr, kUp), "no pair asked for: the arrow is the game's at once");
    state(armed);
    CHECK(button(nullptr, kUp), "and one it has is not taken away again");
    up(kUp);
    CHECK(!button(nullptr, kUp), "let go");

    // the arrow first, R1 a moment later: the game never sees the arrow
    down(kUp);
    CHECK(!button(nullptr, kUp), "a fresh press is held back");
    wait(60);
    CHECK(!button(nullptr, kUp), "still");
    down(kR1);
    CHECK(!button(nullptr, kUp) && button(nullptr, kR1), "R1 comes with it: the pair is the mod's, R1 the game's too");
    for (int i = 0; i < 40; i++) {
        wait(20);
        if (i == 20) up(kR1);
        CHECK(!button(nullptr, kUp), "the mod's until it is let go, R1 down or not");
    }
    up(kUp);
    CHECK(!button(nullptr, kUp), "let go");
    wait(20);
    CHECK(!button(nullptr, kUp), "and no tap after it");

    // the arrow alone, held: the phone, late by 0.15 s
    down(kUp);
    CHECK(!button(nullptr, kUp), "held back");
    wait(140);
    CHECK(!button(nullptr, kUp), "for 0.15 s");
    wait(15);
    CHECK(button(nullptr, kUp), "then it is the game's");
    down(kR1);
    CHECK(button(nullptr, kUp), "and stays so, R1 or not");
    up(kR1), up(kUp);
    CHECK(!button(nullptr, kUp), "let go");

    // the arrow alone, tapped: the phone as it is let go
    down(kUp);
    CHECK(!button(nullptr, kUp), "held back");
    wait(70);
    up(kUp);
    CHECK(button(nullptr, kUp), "a tap reaches the game when it is let go");
    wait(60);
    CHECK(button(nullptr, kUp), "long enough to be seen");
    wait(50);
    CHECK(!button(nullptr, kUp) && !button(nullptr, kUp), "and once");

    // the mod's own hiding comes first: no tap out of it afterwards
    down(kUp);
    CHECK(!button(nullptr, kUp), "held back");
    g_testNow += 20;
    state("{\"cap\":0,\"hide\":2048,\"wait\":2048,\"with\":1024}");
    CHECK(!button(nullptr, kUp), "hidden");
    wait(20);
    up(kUp);
    CHECK(!button(nullptr, kUp), "let go: nothing");
    wait(200);
    CHECK(!button(nullptr, kUp), "and nothing later");

    // the mod silent (the pause menu): nothing is held back; another pad and another arrow are left alone
    g_testNow += 500;
    down(kUp);
    CHECK(button(nullptr, kUp), "the mod silent: at once");
    up(kUp);
    (void)button(nullptr, kUp);
    state(armed);
    down(12);
    CHECK(button(nullptr, 12), "D-pad down isn't the pair's");
    up(12);
    (void)button(nullptr, 12);
    state("{\"cap\":0,\"hide\":0}");
    g_padUp = 0;
    unhook();
}

// ---- R1 is the game's: at once, for as long as it is held, whatever else is down

static void r1Tests(bool (*button)(void*, int)) {
    constexpr int kR1 = 10;
    // (the menu's arrow waits for R1, and a camera button is kept from the game: neither touches R1 itself)
    const char* const on = "{\"cap\":0,\"hide\":256,\"wait\":2048,\"with\":1024}";
    CHECK(tryHook() == HOOK_DONE, "hooked for R1");
    g_padUp = ~0u;
    state(on);
    CHECK(!button(nullptr, kR1), "R1 up");
    for (int mate : {-1, 8, 9, 11}) {  // alone, with R3, L1, D-pad up
        g_padUp &= ~(1u << kR1);
        CHECK(button(nullptr, kR1), "the game gets R1 at the press");
        if (mate >= 0) g_padUp &= ~(1u << mate), (void)button(nullptr, mate);
        for (int t = 0; t < 1000; t += 50) {
            g_testNow += 50, state(on);
            CHECK(button(nullptr, kR1), "and for as long as it is held");
        }
        g_padUp = ~0u;
        if (mate >= 0) (void)button(nullptr, mate);
        CHECK(!button(nullptr, kR1), "and no longer");
    }
    state("{\"cap\":0,\"hide\":0}");
    g_padUp = 0;
    unhook();
}

int main() {
    uint8_t* page = sdlNear(reinterpret_cast<void*>(&viceHookDetour));
    if (!page) return printf("FAIL no memory near the code\n"), 1;
    uint8_t* sdl = page + 64;
    auto button = reinterpret_cast<bool (*)(void*, int)>(sdl);
    g_testSdl = reinterpret_cast<HMODULE>(0x1234);
    g_testButtonFn = sdl;

    // SDL3.dll not hooked by ViceHook yet: the plugin waits
    memcpy(sdl, "\x48\x89\x5C\x24\x08\x57\x48\x83", 8);  // an ordinary function start
    CHECK(tryHook() == HOOK_WAIT, "waits while ViceHook hasn't hooked SDL_GetGamepadButton");
    g_testSdl = nullptr;
    CHECK(tryHook() == HOOK_WAIT, "waits while SDL3.dll isn't loaded");
    g_testSdl = reinterpret_cast<HMODULE>(0x1234);

    // ViceHook's hook: the jump to its detour
    jumpTo(sdl, reinterpret_cast<void*>(&viceHookDetour));
    CHECK(button(nullptr, 1) == true, "before: ViceHook's detour answers through the jump");
    CHECK(tryHook() == HOOK_DONE, "hooks over ViceHook's jump");
    CHECK(g_hooked.load(), "says it's hooked");
    CHECK(sdl[0] == 0xE9 && memcmp(sdl + 5, "\xCC\xCC\xCC", 3) == 0, "still a 5-byte jump; the bytes after it kept");

    g_viceHookCalls = 0;
    CHECK(button(nullptr, 1) == true && g_viceHookCalls == 1, "nothing hidden yet: ViceHook still sees and answers");
    state("{\"cap\":12.5,\"hide\":6}");
    CHECK(g_cap.load() == 12.5f, "the cap is read");
    g_viceHookCalls = 0;
    CHECK(button(nullptr, 1) == false, "Circle (bit 1) hidden from the game");
    CHECK(button(nullptr, 2) == false, "Square (bit 2) hidden from the game");
    CHECK(button(nullptr, 0) == true, "Cross still reaches the game");
    CHECK(g_viceHookCalls == 3, "ViceHook's detour still ran for each read");
    CHECK(g_kept[1].load() == 1 && g_kept[2].load() == 1 && g_kept[0].load() == 0, "the kept presses are counted");
    CHECK(g_reads[0].load() >= 1 && g_reads[1].load() >= 2, "the reads are counted");
    g_testNow += 399;
    CHECK(button(nullptr, 1) == false, "still hidden 0.4 s after the last state");
    g_testNow += 2;
    CHECK(button(nullptr, 1) == true, "back to the game once the states stop");
    state("{\"cap\":0,\"hide\":0}");
    CHECK(button(nullptr, 1) == true && g_cap.load() == 0.f, "manual off: nothing hidden, no cap");

    state("{\"cap\":-3,\"hide\":-1}");
    CHECK(g_cap.load() == 0.f && g_hide.load() == 0u, "bad values are ignored");
    state("{\"hide\":\"x\"}");
    CHECK(g_hide.load() == 0u, "text where a number should be is ignored");
    state("{\"cap\":1e9,\"hide\":2}");
    CHECK(g_cap.load() == 0.f && g_hide.load() == 2u, "a cap out of range is none");
    state("garbage");
    CHECK(g_hide.load() == 0u, "not JSON: nothing hidden");

    CHECK(stillHooked(), "its jump is still there");
    // ViceHook hooks again (SDL3.dll reloaded, or its hook taken off and put back): the jump isn't ours
    jumpTo(sdl, reinterpret_cast<void*>(&otherDetour));
    CHECK(!stillHooked(), "sees that the jump changed");
    g_hooked.store(false);
    CHECK(tryHook() == HOOK_DONE, "hooks the new jump");
    state("{\"cap\":0,\"hide\":4}");
    CHECK(button(nullptr, 2) == false && button(nullptr, 3) == true, "and filters through it");
    g_testSdl = reinterpret_cast<HMODULE>(0x5678);
    CHECK(!stillHooked(), "a different SDL3.dll handle: not ours any more");
    g_testSdl = reinterpret_cast<HMODULE>(0x1234);

    // unhook puts ViceHook's jump back
    uint64_t before;
    memcpy(&before, sdl, 8);
    unhook();
    uint64_t after;
    memcpy(&after, sdl, 8);
    CHECK(!g_hooked.load(), "unhooked");
    CHECK(after != before && sdl[0] == 0xE9, "the jump goes back to ViceHook's detour");
    CHECK(button(nullptr, 2) == true, "nothing filtered after unhooking");
    unhook();
    CHECK(true, "a second unhook is harmless");

    // unhook leaves a jump alone that isn't ours
    CHECK(tryHook() == HOOK_DONE, "hooked again");
    jumpTo(sdl, reinterpret_cast<void*>(&viceHookDetour));
    memcpy(&before, sdl, 8);
    unhook();
    memcpy(&after, sdl, 8);
    CHECK(after == before, "someone else's jump is left as it is");

    CHECK(g_relay != nullptr, "one relay page, used again: no new page per hook");

    // Vice Shift's plugin, or this one's under its old name: never in front of it, so the two can't call each other
    jumpTo(sdl, reinterpret_cast<void*>(&viceHookDetour));
    memcpy(&before, sdl, 8);
    for (const wchar_t* name : {L"ViceThrottle.asi", L"ViceShift.asi"}) {
        g_testPlugin = name;
        CHECK(tryHook() == HOOK_NO, "with the other plugin loaded: not hooked");
    }
    memcpy(&after, sdl, 8);
    CHECK(after == before && !g_hooked.load(), "and the jump is left as it is");
    pEmit = fakeEmit;
    sayHello();
    pEmit = nullptr;
    CHECK(has(g_helloJson, "\"family\":true}"), "the hello says so");
    CHECK(has(g_helloJson, "\"pad\":0,\"gradient\":true,\"styled\":true"), "and the pad and what can be drawn");
    g_testPlugin = nullptr;
    // loaded under some other name (a copy): known by whose code the jump's relay leads to, behind a marked one too
    uint8_t* other = page + 1024;
    memset(other, 0, 128);
    const uint64_t theirs = reinterpret_cast<uint64_t>(&otherDetour), hop = reinterpret_cast<uint64_t>(other + 64);
    memcpy(other, "\xFF\x25\0\0\0\0", 6);
    memcpy(other + 6, &hop, 8);
    memcpy(other + 64, "\xFF\x25\0\0\0\0", 6);
    memcpy(other + 64 + 6, &theirs, 8);
    memcpy(other + 64 + 16, "ViceRly1", 8);
    memcpy(other + 64 + 24, &theirs, 8);
    g_testCode = reinterpret_cast<const void*>(&otherDetour);
    g_testCodeName = L"C:\\ViceShift mods\\tmp_VICETHROTTLE_3.asi";
    jumpTo(sdl, other);
    CHECK(tryHook() == HOOK_NO, "a copy of the other plugin is known by its code");
    g_testCodeName = L"C:\\ViceShift mods\\ViceHook.dll";
    CHECK(tryHook() == HOOK_DONE, "ViceHook's own hook is hooked, whatever its folder is called");
    // the other one loads later and hooks over this one: this one stays behind it, and when it goes the line goes on
    const uint64_t mineRelay = reinterpret_cast<uint64_t>(g_relay);
    memcpy(other + 128, "\xFF\x25\0\0\0\0", 6);
    memcpy(other + 128 + 6, &mineRelay, 8);  // (stands for the other's filter, which calls this one's relay next)
    jumpTo(sdl, other + 128);
    g_testPlugin = L"ViceThrottle.asi";
    CHECK(!stillHooked(), "hooked over");
    g_hooked.store(false);
    CHECK(tryHook() == HOOK_NO && g_behind, "it stays behind");
    state("{\"cap\":0,\"hide\":2}");
    g_viceHookCalls = 0;
    (void)button(nullptr, 1);
    CHECK(g_kept[1].load() > 1, "its filter still runs there");
    g_next.store(&viceHookDetour);
    unhook();
    state("{\"cap\":0,\"hide\":2}");
    g_viceHookCalls = 0;
    CHECK(button(nullptr, 1) == true && g_viceHookCalls == 1, "unloaded: the read goes on past it to ViceHook");
    // as good as new for the tests below
    g_testPlugin = nullptr, g_testCode = nullptr, g_behind = false, g_relay = nullptr;
    state("{\"cap\":0,\"hide\":0}");
    jumpTo(sdl, reinterpret_cast<void*>(&viceHookDetour));
    CHECK(tryHook() == HOOK_DONE, "alone again: hooked as ever");
    unhook();
    gateTests(button);
    r3Tests(button);
    pairTests(button);
    r1Tests(button);
    gearboxTests();
    inCarTests();
    chaseTests();
    printf("%s: %d failed\n", g_failed ? "FAIL" : "PASS", g_failed);
    return g_failed ? 1 : 0;
}
