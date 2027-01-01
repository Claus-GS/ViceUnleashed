// Tests ViceFlight.cpp on Linux, on real machine code: a stand-in game image with the camera manager's call and the
// hand-off at the places they have in game build 1.0.2.1, an aircraft flown past it frame by frame, and stand-ins for ViceHook's natives, events and guarded read.
//   g++ -std=c++17 -I plugin/test plugin/test/hook_test.cpp -o build/hook_test && build/hook_test
#include <cstddef>
#include <cstdio>
#include <cwchar>
#include <string>
#include <functional>
#include <vector>

#include "../ViceFlight.cpp"

ULONGLONG g_testNow = 1000000;
int g_testSlept;
bool g_testFull, g_testLocked;

static int g_failed, g_passed;
#define CHECK(c, ...)                                         \
    do {                                                      \
        const bool ok_ = (c);                                 \
        (ok_ ? g_passed : g_failed)++;                        \
        printf(ok_ ? "pass " : "FAIL "), printf(__VA_ARGS__); \
        if (!ok_) printf(" (line %d)", __LINE__);             \
        printf("\n");                                         \
    } while (0)
static bool has(const std::string& text, const char* part) { return text.find(part) != std::string::npos; }
static bool near_(float a, float b, float by) { return std::fabs(a - b) <= by; }

// ---- the stand-in game

static uint8_t* g_image;
template <class T> static void put(uintptr_t rva, T v) { memcpy(g_image + rva, &v, sizeof(v)); }
static void longJump(uint8_t* at, const void* to) {  // jmp [rip+0]: no register changed
    at[0] = 0xFF, at[1] = 0x25, memset(at + 2, 0, 4), memcpy(at + 6, &to, 8);
}

// The manager's code round its call: go(regs, at) loads every register the hand-off may read and jumps to the call AT.
// The hand-off's original (seenByGame) notes what it was given, and changes it all as a real one may.
struct Regs {
    uint64_t rax, rcx, rdx, r8, r9, r10, r11, rsi, rsp, back, flags;
    alignas(16) uint8_t xmm[6][16];
};
extern "C" {
Regs g_seen;
uint64_t g_goRsp;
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

constexpr uintptr_t kOtherCall = 0x00C70000;  // another caller of the hand-off, in the game
static uint8_t* g_modCall;                    // and one outside its image: another mod's hook that passes the frame on
static uint8_t g_vehicle[0x200], g_view[0x200], g_frame[0x200], g_director[0x400];

static void callFrom(uint8_t* call, uint8_t* to) {  // E8 to the hand-off, then back to the test
    const int32_t rel = static_cast<int32_t>(to - (call + 5));
    call[0] = 0xE8, memcpy(call + 1, &rel, 4);
    longJump(call + 5, reinterpret_cast<const void*>(&goBack));
}

// ---- stand-ins for ViceHook

static int g_asks, g_natives;
static bool g_quickThere = true, g_craftGone;
static uint8_t g_callThere[8];  // the manager's call as the game has it
static bool callIsTheGames() { return memcmp(g_image + kManagerCall, g_callThere, 8) == 0; }
static BOOL fakeMemRead(const void* at, void* out, size_t n) {
    g_asks++;
    if (!at || (g_craftGone && at == g_vehicle + kBody)) return FALSE;
    return memcpy(out, at, n), TRUE;
}
static BOOL fakeMemWrite(void* at, const void* from, size_t n) { return memcpy(at, from, n), TRUE; }
static BOOL fakePages(HANDLE, PVOID info, DWORD bytes) {
    auto* ws = static_cast<PSAPI_WORKING_SET_EX_INFORMATION*>(info);
    for (DWORD i = 0; i < bytes / sizeof(*ws); i++)
        ws[i].VirtualAttributes.Valid = g_quickThere, ws[i].VirtualAttributes.Win32Protection = PAGE_READWRITE;
    return TRUE;
}
static void* fakeBase() { return g_image; }
static uint32_t g_stamp = 1794606036u;
static const char* g_name = "Xbox Series 1.0.2.1";
static uint32_t fakeVersion() { return g_stamp; }
static int fakeBuildName(char* out, int cap) { return snprintf(out, static_cast<size_t>(cap), "%s", g_name); }
static std::string g_logged, g_hello, g_flying, g_landed;
static int g_landings, g_left;
static BOOL fakeEmit(const char* name, const char* json) {
    if (!strcmp(name, "viceflight:plugin")) g_hello = json;
    if (!strcmp(name, "viceflight:flying")) g_flying = json;
    if (!strcmp(name, "viceflight:left")) g_left++;
    if (!strcmp(name, "viceflight:landed")) g_landed = json, g_landings++;
    return TRUE;
}
static std::string g_heard;  // what the plugin subscribed to
static std::vector<std::pair<std::string, EventHandler>> g_handlers;
static int fakeSubscribe(HMODULE, const char* name, EventHandler fn, void*) {
    return g_heard += name, g_handlers.push_back({name, fn}), 1;
}
static bool told(const char* name, const char* json) {  // another mod's message; false: nobody listens to it
    bool heard = false;
    for (auto& h : g_handlers) if (h.first == name) h.second(name, json, nullptr), heard = true;
    return heard;
}
static void fakeLog(const char* line) { g_logged += line, g_logged += "\n"; }
// the natives: the player, the aircraft he uses, and who is at its controls
static uint64_t g_native, g_answer[2];
static bool g_flies = true, g_pilot = true;
static float g_headAt[3];  // where the player's head is, in the world
static bool g_headThere;
static void fakeInit(uint64_t id) { g_native = id; }
static void fakePush(uint64_t) {}
static uint64_t* fakeCall() {
    g_natives++;
    g_answer[0] = g_answer[1] = 0;
    if (g_native == 0x6471F11FF69D8A77ull) g_answer[0] = 7;
    if (g_native == 0xE5D157829F6B52FEull && g_flies) g_answer[0] = 77;
    if (g_native == 0x8F49AC9944BF22DDull) g_answer[0] = g_pilot ? 7 : 8;
    if (g_native == 0xBF1794B1E83F8039ull && g_headThere) {  // (a vector: x and y in one cell, z in the next)
        const float v[4] = {g_headAt[0], g_headAt[1], g_headAt[2], 0};
        memcpy(g_answer, v, sizeof(v));
    }
    return g_answer;
}
static void* guidToVehicle(const Ent* e) { return e->a == 77 ? g_vehicle : nullptr; }
static void* viewState() { return g_view; }

// The hand-off: its own first bytes while the plugin looks at them, seenByGame from then on.
static void handOffLooks() { memcpy(g_image + kHandOff, kHandOffHead, sizeof(kHandOffHead)); }
static void handOffRuns() { longJump(g_image + kHandOff, reinterpret_cast<const void*>(&seenByGame)); }

// The world for the air camera that keeps out of it: one wall, everything at x under g_wallX (none: not a number)
static float g_wallX = std::nanf("");
static int g_rays, g_rayKinds;  // rays so far, and which of the game's kinds of thing the last one asked for
static Ent g_rayIgnored;
static int fakeRaycast(const Vector3* from, const Vector3* to, int flags, Ent ignore, int options, RayHit* hit) {
    g_rays++, g_rayIgnored = ignore, g_rayKinds = flags;
    if (options != 4) return -1;
    if (!(from->x > g_wallX && to->x < g_wallX)) return 0;
    const float t = (from->x - g_wallX) / (from->x - to->x);
    hit->pos = {g_wallX, from->y + (to->y - from->y) * t, from->z + (to->z - from->z) * t, 0};
    return 1;
}

// ---- a flight past the plugin

struct Craft {
    double x = 5, y = 5, z = 200, head = 0;
    float pitch = 0, bank = 0;             // radians
    float camPitch = -4 * kDeg, camDist = 10, camLens = 49.6f, camYaw = 0, camSide = 0;  // the game's camera behind it
    float leaves = 0;                      // metres the shown frame is off the gameplay camera's own
    uint32_t ms = 500000;
    double carry = 0;
    bool looking = false, silent = false, on = true;
    bool fedBack = false;                  // the game begins each frame with the camera put out the frame before
    int kind = 1, n = 0;
    float height = 200;
    std::string extra;

    static void axes(Pose& p, float yaw, float pitch, float roll) {
        const Vec f{std::cos(yaw) * std::cos(pitch), std::sin(yaw) * std::cos(pitch), std::sin(pitch)};
        const Vec r{std::sin(yaw), -std::cos(yaw), 0}, u = airfx::cross(r, f);
        p.forward.set(f), p.right.set(r * std::cos(roll) + u * std::sin(roll));
        p.up.set(u * std::cos(roll) - r * std::sin(roll));
    }
    static Packed pack(double x, double y, double z) {
        const int sx = int(std::floor(x / 32)), sy = int(std::floor(y / 32));
        return {float(x - 32.0 * sx), float(y - 32.0 * sy), float(z), int16_t(sx), int16_t(sy)};
    }
    void say() {
        char json[256];
        snprintf(json, sizeof(json), "{\"kind\":%d,\"on\":%d,\"look\":%d,\"high\":%.2f%s}", kind, on ? 1 : 0, looking ? 1 : 0,
                 double(height), extra.c_str());
        onState("viceflight:state", json, nullptr);
    }
    // One frame: the script's part ten times a second, then the game's own camera and its manager's call.
    void frame(double v, double climb = 0, double dt = 1 / 60.0, uint8_t* call = nullptr) {
        x += v * std::cos(head) * dt, y += v * std::sin(head) * dt, z += climb * dt;
        carry += dt * 1000;
        const auto whole = uint32_t(carry);
        carry -= whole, ms += whole, g_testNow += whole;
        put(kGameMs, ms), put(kGameStep, float(dt));
        height = float(z);
        Pose body{}, before;
        memcpy(&before, g_frame, sizeof(before));
        const Vec from = between(reinterpret_cast<Pose*>(g_vehicle + kBody)->at, before.at);
        axes(body, float(head), pitch, bank), body.at = pack(x, y, z);
        memcpy(g_vehicle + kBody, &body, sizeof(body));
        if (n++ % 6 == 0) {
            if (!silent) say();
            scriptTick(g_testNow);
        }
        Pose cam{};
        axes(cam, float(head) + camYaw, camPitch, 0);
        cam.right.pad = 3.5f, cam.forward.pad = 4.5f, cam.up.pad = 5.5f;
        const Vec f = cam.forward.vec();
        cam.at = pack(x - double(f.x * camDist) + double(cam.right.x * camSide), y - double(f.y * camDist) + double(cam.right.y * camSide),
                      z - double(f.z * camDist) + 1.2);
        if (fedBack) cam = before, cam.at = moved(body.at, from);
        memcpy(g_director + kDirectorFrame, &cam, sizeof(cam));
        cam.at = moved(cam.at, Vec{leaves, 0, 0});
        for (size_t i = 0; i < sizeof(g_frame); i++) g_frame[i] = uint8_t(i * 7);
        memcpy(g_frame, &cam, sizeof(cam)), memcpy(g_frame + kLens, &camLens, 4);
        game = cam;
        Regs r{};
        r.rcx = reinterpret_cast<uint64_t>(g_frame);
        go(&r, call ? call : g_image + kManagerCall);
    }
    Pose game;
    void fly(double seconds, double v, double climb = 0, double fps = 60) {
        for (int i = 0; i < int(seconds * fps); i++) frame(v, climb, 1 / fps);
    }
    airfx::Picture shows() const {  // what the hand-off was given, against the aircraft
        Pose p, body;
        memcpy(&p, g_frame, sizeof(p)), memcpy(&body, g_vehicle + kBody, sizeof(body));
        return airfx::measure(p.right.vec(), p.forward.vec(), p.up.vec(), between(p.at, body.at));
    }
    bool untouched() const { return memcmp(g_frame, &game, sizeof(game)) == 0 && lens() == camLens; }
    float lens() const {
        float l;
        return memcpy(&l, g_frame + kLens, 4), l;
    }
    float dist() const { return airfx::length(between(game.at, reinterpret_cast<const Pose*>(g_vehicle + kBody)->at)); }
};
static const char* tryHook() {  // as on a fresh load
    g_hookWhy = nullptr, g_hookIn = false;
    return hookFrame();
}

int main() {
    g_image = static_cast<uint8_t*>(mmap(nullptr, kImageSize, PROT_READ | PROT_WRITE | PROT_EXEC,
                                         MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0));
    if (g_image == MAP_FAILED) return printf("FAIL no memory for the stand-in game image\n"), 1;
    memcpy(g_image + kHandOff, kHandOffHead, sizeof(kHandOffHead));
    memcpy(g_image + kManagerCall - 8, kManagerLead, 8);
    callFrom(g_image + kManagerCall, g_image + kHandOff), callFrom(g_image + kOtherCall, g_image + kHandOff);
    memcpy(g_callThere, g_image + kManagerCall, 8);
    g_modCall = static_cast<uint8_t*>(mmap(nullptr, 4096, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0));
    longJump(g_image + kGuidToVehicle, reinterpret_cast<const void*>(&guidToVehicle));
    longJump(g_image + kViewState, reinterpret_cast<const void*>(&viewState));
    put(kDirector, reinterpret_cast<uint64_t>(g_director));
    const uint64_t vtable = reinterpret_cast<uint64_t>(g_image + kViewStateVtable);
    memcpy(g_view, &vtable, 8);
    pMemRead = fakeMemRead, pMemWrite = fakeMemWrite, pGameBase = fakeBase;
    pGameVersion = fakeVersion, pGameBuildName = fakeBuildName, pEmit = fakeEmit, pLog = fakeLog, pPages = fakePages;
    pInit = fakeInit, pPush = fakePush, pCall = fakeCall, pSubscribe = fakeSubscribe;

    // ---- what keeps the hook out
    g_stamp = 123, g_name = "Xbox Series 1.0.3.0";
    CHECK(has(tryHook(), "isn't 1.0.2.1") && callIsTheGames(), "another game build: not hooked");
    CHECK(has(g_logged, "Xbox Series 1.0.3.0, timestamp 123"), "and the log says what ViceHook calls this build");
    g_stamp = 1794606036u, g_name = "";
    CHECK(hookFrame() != nullptr && callIsTheGames(), "asked once a load: the answer stays");
    g_image[kHandOff] = 0x40;
    CHECK(has(tryHook(), "hand-off isn't") && callIsTheGames(), "the hand-off starts with other bytes: not hooked");
    g_image[kHandOff] = 0x56, g_image[kManagerCall - 5] = 0x25;
    CHECK(has(tryHook(), "manager isn't") && callIsTheGames(), "the manager's call isn't as it is known: not hooked");
    g_image[kManagerCall - 5] = kManagerLead[3], g_image[kViewState] = 0xCC;
    CHECK(has(tryHook(), "a function") && callIsTheGames(), "no function where one is called: not hooked");
    g_image[kViewState] = 0xFF, callFrom(g_image + kManagerCall, g_image + kHandOff + 0x40);
    CHECK(has(tryHook(), "manager isn't") && has(g_logged, "goes to +0xF51CF0"), "the call goes elsewhere in the game: not hooked");
    callFrom(g_image + kManagerCall, g_image + kHandOff), g_testFull = true;
    CHECK(has(tryHook(), "no memory near") && callIsTheGames(), "no memory near the game: said so");
    g_testFull = false, g_testLocked = true;
    CHECK(has(tryHook(), "Windows won't") && callIsTheGames(), "no page can be made to run: said so");
    g_testLocked = false;

    // ---- nothing of it in the game before the first flight, and one look at a flag when not flying
    Craft c;
    g_hookWhy = nullptr, g_hookIn = false;
    onSet("viceflight:set", "{\"kind\":1}", nullptr);
    onHello("", "", nullptr);
    CHECK(scriptTick(g_testNow) == 100 && g_heard.empty(), "not flown yet: no other mod is listened to");
    CHECK(callIsTheGames() && g_hello == "{\"version\":1,\"build\":\"" MG_VERSION_STR "\"}", "loaded, not flown: no hook. %s", g_hello.c_str());
    c.kind = 0, c.extra = "", c.say();
    CHECK(!g_kind.load(), "not flying is said as such");
    c.kind = 1;

    // ---- the thunk
    c.say(), c.ms += 50, put(kGameMs, c.ms), scriptTick(g_testNow);
    handOffRuns();
    c.frame(30);
    CHECK(!callIsTheGames() && g_hookIn && g_flight.on && g_craft.load() == g_vehicle, "the first flight puts the hook in and finds the aircraft");
    {
        Regs r;
        auto* b = reinterpret_cast<uint8_t*>(&r);
        for (size_t i = 0; i < sizeof(r); i++) b[i] = uint8_t(i * 13 + 5);
        r.rcx = reinterpret_cast<uint64_t>(g_frame);
        go(&r, g_image + kManagerCall);
        const Regs& s = g_seen;
        CHECK(s.rax == r.rax && s.rcx == r.rcx && s.rdx == r.rdx && s.r8 == r.r8 && s.r9 == r.r9 && s.r10 == r.r10 &&
                  s.r11 == r.r11 && s.rsi == r.rsi && memcmp(s.xmm, r.xmm, sizeof(r.xmm)) == 0,
              "the hand-off gets every register as the manager set it");
        CHECK(s.back == reinterpret_cast<uint64_t>(g_image + kManagerCall + 5) && s.rsp == g_goRsp - 8 && (s.flags & 1),
              "with the manager's own return address, stack and flags");
    }

    // ---- the picture: a cruise, on every frame
    c.fly(8, 28);
    {
        const airfx::Picture p = c.shows();
        CHECK(near_(p.pitch, -9 * kDeg, 0.2f * kDeg) && near_(p.below, 9 * kDeg, 0.2f * kDeg) && near_(p.roll, 0, 0.01f * kDeg) &&
                  near_(p.side, 0, 0.1f * kDeg),
              "a helicopter's cruise: looks down %.2f, the aircraft %.2f below the centre", -p.pitch / kDeg, p.below / kDeg);
        CHECK(near_(p.dist / airfx::measure(c.game.right.vec(), c.game.forward.vec(), c.game.up.vec(),
                                            between(c.game.at, reinterpret_cast<Pose*>(g_vehicle + kBody)->at)).dist, 1.2f, 0.01f),
              "1.2 times as far back as the game's own");
        Pose p2;
        memcpy(&p2, g_frame, sizeof(p2));
        bool rest = p2.right.pad == 3.5f && p2.forward.pad == 4.5f && p2.up.pad == 5.5f;
        for (size_t i = kLens + 4; i < sizeof(g_frame); i++) rest = rest && g_frame[i] == uint8_t(i * 7);
        for (size_t i = sizeof(Pose); i < kLens; i++) rest = rest && g_frame[i] == uint8_t(i * 7);
        CHECK(rest, "nothing else in the frame is touched");
        CHECK(g_tally.by[PLACED] == g_tally.frames && g_tally.frames > 450, "placed on every one of %u frames", g_tally.frames.load());
    }
    // over the borders of the game's 32 m squares there is no jump
    {
        float jump = 0;
        Pose was;
        memcpy(&was, g_frame, sizeof(was));
        c.head = 0.7;
        c.fly(3, 28);
        memcpy(&was, g_frame, sizeof(was));
        for (int i = 0; i < 600; i++) {
            c.frame(28);
            Pose p;
            memcpy(&p, g_frame, sizeof(p));
            jump = std::max(jump, std::fabs(airfx::length(between(was.at, p.at)) - 28 / 60.f)), was = p;
        }
        CHECK(jump < 0.02f, "280 m across nine squares: no step off by more than %.4f m", jump);
    }

    // ---- frames that aren't ours
    const uint32_t other = g_tally.by[OTHER_CALL], frames = g_tally.frames;
    c.frame(28, 0, 1 / 60.0, g_image + kOtherCall);
    CHECK(c.untouched() && g_tally.by[OTHER_CALL] == other && g_tally.frames == frames, "another caller in the game: never comes by here");
    c.fly(2, 28);
    {
        // another mod leads the manager's call through itself after us, and passes the frame on to our thunk
        const uint8_t load[] = {0xFF, 0x15, 0x0E, 0, 0, 0};  // call [rip+0Eh]
        memcpy(g_modCall, load, sizeof(load));
        longJump(g_modCall + 6, reinterpret_cast<const void*>(&goBack));
        memcpy(g_modCall + 20, &g_thunk, 8);
        c.frame(28, 0, 1 / 60.0, g_modCall);
        CHECK(!c.untouched() && near_(c.shows().pitch, -9 * kDeg, 0.3f * kDeg), "passed on by another mod's hook: placed all the same");
    }
    c.leaves = 40;
    c.frame(28);
    CHECK(c.untouched() && g_lastWhy == NOT_SHOWN, "a cut to another camera: its first frame is already its own");
    c.fly(1, 28);
    CHECK(c.untouched(), "and stays so");
    c.leaves = 0;
    c.frame(28);
    CHECK(c.untouched() || near_(c.shows().pitch, c.camPitch, 0.2f * kDeg), "back: it begins at the game's own picture");
    c.fly(4, 28);
    {
        // a camera that comes in bit by bit: ours leaves with it, no jump
        float jump = 0;
        Vec was = between(c.game.at, reinterpret_cast<Pose*>(g_frame)->at);
        for (int i = 0; i < 90; i++) {
            c.leaves += 0.25f;
            c.frame(28);
            const Vec now = between(c.game.at, reinterpret_cast<Pose*>(g_frame)->at);
            jump = std::max(jump, airfx::length(now - was)), was = now;
        }
        // (for the first frame or two it isn't known to be another's: ours stays put while that one goes its 0.25 m)
        CHECK(jump < 0.25f + 0.1f && c.untouched(), "another camera blended in: ours eases out with it (%.3f m a frame at most)", jump);
        c.leaves = 0;
        c.fly(4, 28);
    }
    c.camDist = 1.2f;
    c.frame(28);
    CHECK(c.untouched() && g_lastWhy == BEHIND_IT_NOT, "a camera on the nose or in the cockpit: left alone");
    c.camDist = 10, c.fly(2, 28);
    {
        const int32_t mode = 2, third = 0;
        memcpy(g_view + kViewMode, &mode, 4);
        c.fly(0.2, 28);
        CHECK(c.untouched() && g_lastWhy == FIRST_PERSON, "first person: left alone");
        memcpy(g_view + kViewMode, &third, 4);
        c.fly(4, 28);
        CHECK(!c.untouched(), "third person again: placed again");
        // first person asked for by the mod, given back, and left by the player
        const auto mode_ = [](int32_t m) { memcpy(g_view + kViewMode, &m, 4); };
        const auto asked = [] { int32_t r; memcpy(&r, g_view + kViewRequest, 4); return r; };
        const int32_t none = -1;
        memcpy(g_view + kViewRequest, &none, 4);
        c.fly(0.2, 28);
        CHECK(asked() == -1, "the view isn't touched while nobody asks");
        c.extra = ",\"first\":1";
        c.fly(0.3, 28);
        CHECK(asked() == 2, "first person asked for");
        mode_(2), c.fly(0.5, 28);
        CHECK(asked() == 2 && c.untouched(), "and held");
        c.extra.clear(), c.fly(0.3, 28);
        CHECK(asked() == 0, "no longer wanted: third person asked for");
        mode_(0), c.fly(0.3, 28);
        CHECK(asked() == -1, "and once it is there the request is as it was");
        c.extra = ",\"first\":1", c.fly(0.3, 28), mode_(2), c.fly(0.3, 28), mode_(0);
        c.fly(0.2, 28);
        CHECK(asked() == 2, "out of it for a moment: still asked for");
        c.fly(0.5, 28);
        CHECK(asked() == -1 && g_left == 1, "left by the player: let go of, and said");
        c.extra.clear(), c.fly(4, 28);
        CHECK(!c.untouched(), "and the air camera is back");
    }
    for (const char* e : {"viceunleashed:chase", "viceshift:chase"}) {
        CHECK(told(e, "{\"on\":0}"), "the drift camera's word is listened to");
        c.fly(0.2, 28);
        CHECK(g_lastWhy == PLACED, "a drift camera that is off is no reason to stand aside");
        for (int i = 0; i < 90; i++) told(e, "{\"anew\":3,\"on\":1,\"rule\":1,\"yaw\":1.5}"), c.frame(28);
        CHECK(c.untouched() && g_lastWhy == DRIFT_CAM, "while a drift camera is up ours stands aside");
        c.fly(5, 28);
        CHECK(!c.untouched(), "and is back a second after");
    }

    // ---- the player's look, the mod's switch, silence, a pause
    c.looking = true;
    c.fly(0.2, 28);
    {
        const float was = c.shows().pitch;
        c.camPitch -= 20 * kDeg;
        c.fly(1.5, 28);
        CHECK(near_(was - c.shows().pitch, 20 * kDeg, 0.2f * kDeg), "a look 20 degrees down is a look 20 degrees down");
        c.camPitch += 20 * kDeg, c.looking = false;
        c.fly(4, 28);
    }
    {
        Pose was, now;
        memcpy(&was, g_frame, sizeof(was));
        for (int i = 0; i < 30; i++) c.frame(0, 0, 0);  // (the game's clock stands, and so does the aircraft)
        memcpy(&now, g_frame, sizeof(now));
        CHECK(airfx::length(between(was.at, now.at)) < 0.01f && near_(now.forward.z, was.forward.z, 1e-4f), "paused: the picture stands still");
        // the pause menu proper: no script runs for ten seconds, the mod's nor the plugin's
        const int landings = g_landings;
        g_testNow += 10000;
        c.n = 0, c.silent = true, c.frame(28);  // (the plugin's script is first back, the mod's word comes after it)
        c.silent = false;
        memcpy(&now, g_frame, sizeof(now));
        CHECK(g_landings == landings && !c.untouched() && near_(now.forward.z, was.forward.z, 1e-3f), "back from ten seconds of it: the same picture");
        c.fly(1, 28);
    }
    c.on = false;
    c.fly(0.4, 28);
    CHECK(!c.untouched(), "switched off: it goes back over most of a second");
    c.fly(1, 28);
    CHECK(c.untouched() && g_lastWhy == OFF, "to the game's own");
    c.on = true;
    c.fly(3, 28);
    c.silent = true;
    c.fly(0.9, 28);
    CHECK(g_lastWhy == OFF, "the mod silent (it failed, or was taken off): the word goes stale");
    c.fly(1, 28);
    CHECK(c.untouched() && !g_flight.on && !g_craft.load(), "and the plugin lets go of the aircraft");
    CHECK(g_landings == 1 && has(g_landed, "\"frames\":") && has(g_landed, "another camera shows "), "the flight's numbers: %s", g_landed.c_str());
    {
        const int natives = g_natives, asks = g_asks;
        const uint32_t was = g_tally.frames;
        for (int i = 0; i < 100; i++) c.frame(28);
        CHECK(g_natives == natives && g_asks == asks && g_tally.frames == was && c.untouched(), "not flying: nothing read, nothing asked");
    }
    c.silent = false, g_pilot = false;
    c.fly(1, 28);
    CHECK(!g_craft.load() && c.untouched(), "a passenger: the game's own camera");
    g_pilot = true;

    // ---- a plane, its landing, the settings, the lens
    c.kind = 2, c.z = 400;
    c.fly(8, 95);
    CHECK(near_(c.shows().pitch, 5 * kDeg, 0.2f * kDeg) && near_(c.lens(), 63.6f, 0.1f), "a plane at full speed: %.1f down, the lens %.1f",
          -c.shows().pitch / kDeg, c.lens());
    c.bank = 40 * kDeg;
    c.fly(4, 60);
    CHECK(near_(c.shows().roll, 24 * kDeg, 0.1f * kDeg), "banked 40: the horizon keeps %.1f", c.shows().roll / kDeg);
    c.bank = 0;
    onSet("viceflight:set", "{\"kind\":2,\"look\":12,\"below\":3,\"back\":1,\"lens\":0,\"fast_lens\":0,\"bank\":99,\"climb\":\"x\"}", nullptr);
    c.fly(6, 45);
    CHECK(near_(c.shows().pitch, -12 * kDeg, 0.2f * kDeg) && near_(c.shows().below, 3 * kDeg, 0.2f * kDeg) && c.lens() == c.camLens,
          "the menu's own picture: %.1f down, %.1f below", -c.shows().pitch / kDeg, c.shows().below / kDeg);
    CHECK(g_set[1].bank == 1 && g_set[1].climb == airfx::plane().climb && near_(g_set[0].look, 9 * kDeg, 1e-5f),
          "a number out of bounds is held to them, one that isn't a number is passed over, the helicopter's stay");
    onSet("viceflight:set", "{\"kind\":2}", nullptr);
    CHECK(near_(g_set[1].look, -5 * kDeg, 1e-5f), "and nothing named: the starting values again");
    c.kind = 1, c.z = 5;
    c.fly(6, 2);
    CHECK(near_(c.shows().pitch, -20 * kDeg, 0.3f * kDeg) && near_(c.shows().below, 11 * kDeg, 0.3f * kDeg),
          "a helicopter low and slow: %.1f down, %.1f below", -c.shows().pitch / kDeg, c.shows().below / kDeg);
    c.z = 200;

    // ---- the menu's numbers
    c.extra = ",\"say\":1";
    c.fly(10.2, 28);
    CHECK(has(g_flying, "\"ok\":true") && has(g_flying, "\"why\":\"placed\"") && has(g_flying, "\"speed\":28.0"), "the menu: %s", g_flying.c_str());
    c.on = false;
    c.fly(3, 28);
    CHECK(c.untouched(), "switched off: the game's own camera");
    c.on = true, c.extra = "";
    c.fly(1.5, 28);

    // ---- memory that goes away, and the long way to it
    g_quickThere = false, g_asks = 0;
    c.fly(10, 28);
    // Four places are read, each asked about again after 2 to 3.2 s. Which of those a place gets goes by its address, and
    // that is another one at every start: 5 times each at the most.
    CHECK(g_asks <= 4 * 5 && !c.untouched(), "ten seconds without Windows' quick answer: ViceHook asked %d times", g_asks);
    g_craftGone = true;
    for (int i = 0; i < 20; i++) g_testNow += 50, c.silent = true, c.n = 1, c.frame(28);  // (the script thread held up)
    CHECK(c.untouched() && g_lastWhy == UNSOUND, "the aircraft's memory gone while the script is held up: not read");
    g_craftGone = false, g_quickThere = true, c.silent = false, c.n = 0;
    c.fly(3, 28);
    CHECK(!c.untouched(), "there again: placed again");
    {
        Pose bad{};
        memcpy(g_vehicle + kBody, &bad, sizeof(bad));
        Regs r{};
        memcpy(g_frame, &c.game, sizeof(Pose)), memcpy(g_frame + kLens, &c.camLens, 4);
        r.rcx = reinterpret_cast<uint64_t>(g_frame);
        go(&r, g_image + kManagerCall);
        CHECK(c.untouched(), "something else where the aircraft was: left alone");
        c.fly(3, 28);
    }

    // ---- the air camera keeps out of the world (roomfx.h; plugin/test/room_test.cpp has the rule itself)
    {
        const auto shown = [] {
            Pose p;
            return memcpy(&p, g_frame, sizeof(p)), p;
        };
        const auto camX = [&] { return double(shown().at.x) + 32.0 * shown().at.sx; };
        pRaycast = fakeRaycast;
        c.fly(6, 0);  // (hovering, so that a wall stays where it is behind him)
        const Pose open = shown();
        const airfx::Picture before = c.shows();
        g_rays = 0;
        c.fly(1, 0);
        CHECK(g_rays == 0 && memcmp(&open, g_frame, sizeof(open)) == 0, "the mod didn't ask for it: no ray, and the camera is where it was");
        viceRoomSet(true, {});
        c.fly(2, 0);
        CHECK(g_rays >= 9 && g_rays <= 11 && g_rayIgnored.a == 77, "asked for: hovering, a look every 0.2 s (the script's ticks here are 0.1 s apart), one ray, through his own aircraft (%d in 2 s)", g_rays);
        CHECK(memcmp(&open, g_frame, sizeof(open)) == 0, "the open sky: the camera is where the rule has it, to the last bit");
        // a wall half way between the aircraft and its camera
        const double back = c.x - camX();
        g_wallX = float(c.x - back / 2);
        float most = 0;
        double was = camX();
        for (int i = 0; i < 120; i++) {
            c.frame(0);
            most = std::max(most, float(std::fabs(camX() - was))), was = camX();
        }
        const airfx::Picture in = c.shows();
        const Pose close = shown();
        CHECK(camX() > double(g_wallX) + 0.4 && camX() < double(g_wallX) + 0.7, "a wall half way to the camera (%.1f m behind him): the camera is %.2f m in front of it",
              back / 2, camX() - double(g_wallX));
        CHECK(near_(in.below, before.below, 0.002f) && near_(in.side, before.side, 0.002f) && near_(in.pitch, before.pitch, 0.002f) &&
              in.dist < before.dist * 0.56f && in.dist > before.dist * 0.4f, "along the same line: the aircraft is where it was in the picture, nearer (%.1f m for %.1f)",
              in.dist, before.dist);
        CHECK(memcmp(&close.right, &open.right, sizeof(Axis) * 3) == 0, "and the view looks the same way");
        CHECK(most < back * 0.25, "it came in over a few frames (%.2f m in one at the most)", most);
        CHECK(scriptTick(g_testNow) == 0 && g_rayKinds == -1, "with something in the way the script looks on every tick, for every kind of thing");
        // numbers the mod says while the game runs, for tuning: how far off a wall, and which kinds of thing a ray meets
        {
            roomfx::Said said;
            said.skin = 1.5f, said.kinds = 4294967039.0;
            g_logged.clear();
            viceRoomSet(true, said);
            c.fly(2, 0);
            // (off the wall along the camera's own line, which slopes: 0.73 of that straight out from it)
            CHECK(camX() > double(g_wallX) + 1.0 && camX() < double(g_wallX) + 1.2 && g_rayKinds == ~0x100 && has(g_logged, "the air camera at walls, as the mod says now: 1.50 m off"),
                  "the mod says 1.5 m off a wall, and no plants: the camera is %.2f m in front of it, and the rays leave the game's bit 256 out", camX() - double(g_wallX));
            g_logged.clear();
            viceRoomSet(true, said);
            CHECK(g_logged.empty(), "(said again: nothing more in the log)");
            viceRoomSet(true, {});
            c.fly(2, 0);
            CHECK(camX() > double(g_wallX) + 0.4 && camX() < double(g_wallX) + 0.7 && g_rayKinds == -1 && has(g_logged, "as built again"), "no numbers any more: as built again");
        }
        g_wallX = std::nanf("");
        c.fly(4, 0);
        CHECK(memcmp(&open, g_frame, sizeof(open)) == 0, "the wall gone: back where the rule has it, to the last bit");
        CHECK(scriptTick(g_testNow) == 50, "(and a look twenty times a second again)");
        // switched off with a wall there
        g_wallX = float(c.x - back / 2);
        c.fly(2, 0);
        viceRoomSet(false, {});
        g_rays = 0;
        c.fly(4, 0);
        CHECK(g_rays == 0 && memcmp(&open, g_frame, sizeof(open)) == 0, "switched off with the wall there: no ray, and the camera goes back out");
        // into first person with the camera in at a wall, and out of it again where nothing is: what the script found
        // last was for where the camera was then, and it doesn't set off for it
        {
            viceRoomSet(true, {});
            c.fly(2, 0);
            const bool wasIn = !g_flyer.fit.whole();
            const int32_t firstPerson = 2, third = 0;
            memcpy(g_view + kViewMode, &firstPerson, 4);
            c.fly(2, 0);
            const bool out = g_flyer.fit.whole() && g_lastWhy == FIRST_PERSON;
            g_wallX = std::nanf("");
            memcpy(g_view + kViewMode, &third, 4);
            bool whole = true;
            for (int i = 0; i < 30; i++) c.frame(0), whole = whole && g_flyer.fit.whole();
            CHECK(wasIn && out && whole && g_lastWhy == PLACED, "first person and back, the wall gone meanwhile: the camera doesn't come in for where it was");
            c.fly(4, 0);
            g_wallX = float(c.x - back / 2);
            c.fly(2, 0);
            CHECK(!g_flyer.fit.whole(), "(and it comes in for a wall that is there now)");
            g_wallX = std::nanf("");
            c.fly(4, 0);
            CHECK(memcmp(&open, g_frame, sizeof(open)) == 0, "(the open sky again, to the last bit)");
            viceRoomSet(false, {});
            c.fly(1, 0);
        }
        // the log, as he lands
        viceRoomSet(true, {});
        c.fly(2, 0);
        g_logged.clear();
        g_flies = false;
        c.frame(0), c.frame(0), c.frame(0), c.frame(0), c.frame(0), c.frame(0), c.frame(0);
        CHECK(has(g_logged, "the air camera and the world: ") && has(g_logged, "the map ") &&
              has(g_logged, "the way to where its end will be was looked along on ") && has(g_logged, "the camera was in on "),
              "landed: the log says what was in the way and what it cost");
        printf("     %s", g_logged.substr(g_logged.find("the air camera and the world")).c_str());
        g_flies = true, g_wallX = std::nanf("");
        // flying on: a look on every tick of the script's
        c.fly(1, 28);
        g_rays = 0;
        c.fly(2, 28);
        CHECK(g_rays >= 38 && g_rays <= 42, "flying: a look on each of the script's ticks, along the arm and along the way to where its end will be (%d rays in 2 s)", g_rays);
        {
            roomfx::Said said;
            said.lead = 0;
            viceRoomSet(true, said);
            c.fly(1, 28);
            g_rays = 0;
            c.fly(2, 28);
            CHECK(g_rays >= 19 && g_rays <= 21 && has(g_logged, "looking 0.00 s ahead"), "told not to look ahead: along the arm only (%d rays in 2 s)", g_rays);
        }
        viceRoomSet(false, {});
        pRaycast = nullptr;
        c.fly(3, 28);
    }

    // ---- what a frame costs
    {
        // (the quickest of a few goes: a busy machine's pauses are not the camera's)
        const int kN = 40000, kGoes = 5;
        const auto time = [&](bool flying) {
            Regs r{};
            r.rcx = reinterpret_cast<uint64_t>(g_frame);
            double best = 1e9;
            for (int n = 0; n < kGoes; n++) {
                const int64_t t0 = perfNow();
                for (int i = 0; i < kN; i++) {
                    if (flying) put(kGameMs, c.ms), memcpy(g_frame, &c.game, sizeof(Pose)), memcpy(g_frame + kLens, &c.camLens, 4);
                    go(&r, g_image + kManagerCall);
                }
                best = std::min(best, double(perfNow() - t0) / 10 / kN);
            }
            return best;
        };
        const double flying = time(true);
        uint8_t* const was = g_craft.exchange(nullptr);
        const double idle = time(false);
        g_craft.store(was);
        printf("     a frame: %.3f us flying, %.4f us not flying (this machine, Linux)\n", flying, idle);
        CHECK(flying < 15 && idle < 0.1, "within what was promised: 15 us and 0.1 us");
    }

    // ---- a game that took the camera back in as its own: stood down for good
    {
        c.fly(2, 28);
        c.fedBack = true;
        for (int i = 0; i < 400 && !g_fed.load(); i++) c.frame(28);
        const float ran = c.shows().dist;
        c.fedBack = false;
        if (g_fed.load()) {
            c.fly(2, 28);
            CHECK(c.untouched() && g_lastWhy == FED && has(g_logged, "stood down"),
                  "our camera fed back in (it got to %.0f m away): stood down, and said in the log", ran);
        } else {
            CHECK(false, "our camera fed back in goes unnoticed");
        }
    }

    // ---- the glide between views: every view ends up in this frame, so this is where a change of view is glided over
    {
        // (a camera handed on frame by frame while he drives: where it is, which way it looks, its lens)
        struct Shown {
            double x = 120, y = 40, z = 30;  // (8 m short of a border between two of the game's 32 m squares)
            float yaw = 0, pitch = 0, lens = 50;
            uint32_t ms = 900000;
            double carry = 0;
            Pose game;
            bool live = true;  // the script says on every frame that he drives
            void frame(double dt = 1 / 60.0, uint8_t* call = nullptr) {
                carry += dt * 1000;
                const auto whole = uint32_t(carry);
                carry -= whole, ms += whole, g_testNow += whole;
                put(kGameMs, ms), put(kGameStep, float(dt));
                if (live) viceGlideLive(2000);
                Pose cam{};
                Craft::axes(cam, yaw, pitch, 0);
                cam.right.pad = 3.5f, cam.forward.pad = 4.5f, cam.up.pad = 5.5f;
                cam.at = Craft::pack(x, y, z);
                for (size_t i = 0; i < sizeof(g_frame); i++) g_frame[i] = uint8_t(i * 7);
                memcpy(g_frame, &cam, sizeof(cam)), memcpy(g_frame + kLens, &lens, 4);
                game = cam;
                Regs r{};
                r.rcx = reinterpret_cast<uint64_t>(g_frame);
                go(&r, call ? call : g_image + kManagerCall);
            }
            Pose out() const {
                Pose p;
                return memcpy(&p, g_frame, sizeof(p)), p;
            }
            bool untouched() const { return memcmp(g_frame, &game, sizeof(game)) == 0 && outLens() == lens; }
            float outLens() const {
                float l;
                return memcpy(&l, g_frame + kLens, 4), l;
            }
            float off() const { return airfx::length(between(game.at, out().at)); }  // the picture from the camera, metres
            bool rest() const {  // nothing else in the frame is touched
                const Pose p = out();
                bool same = p.right.pad == 3.5f && p.forward.pad == 4.5f && p.up.pad == 5.5f;
                for (size_t i = kLens + 4; i < sizeof(g_frame); i++) same = same && g_frame[i] == uint8_t(i * 7);
                for (size_t i = sizeof(Pose); i < kLens; i++) same = same && g_frame[i] == uint8_t(i * 7);
                return same;
            }
        };
        // not flying any more
        c.kind = 0, c.say();
        g_testNow += 1200, scriptTick(g_testNow);
        const auto third = [] { const int32_t m = 0; memcpy(g_view + kViewMode, &m, 4); };
        third();
        Shown s;
        s.ms = c.ms + 5000;
        CHECK(!g_craft.load() && !g_flight.on && g_glideSeconds.load() == 0, "(landed; the glide is off as the plugin comes)");

        // switched off: a cut is a cut, and the frames aren't looked at
        for (int i = 0; i < 30; i++) s.frame();
        viceGlideAllow(VICE_GLIDE_EVEN, 400);
        s.x += 3, s.frame();
        CHECK(s.untouched() && g_glideFrames.load() == 0, "the glide off: a change of view is a cut, as it was, and no frame is looked at");

        // switched on by the mod
        g_logged.clear();
        viceGlideSet(0.45f);
        CHECK(has(g_logged, "the glide between views is on"), "switched on: said in the log");
        for (int i = 0; i < 30; i++) s.frame();
        CHECK(s.untouched() && g_glideFrames.load() == 30 && g_glideWrote.load() == 0, "on, and nothing changes: the frames are looked at and left as they are");
        s.x += 3, s.frame();
        CHECK(s.untouched() && g_glideBegun.load() == 0, "a cut nobody of ours asked for stays a cut");
        for (int i = 0; i < 30; i++) s.frame();

        // a change of view the mod made: from the seat to the hood, at 50 m/s over a border of squares
        {
            for (int i = 0; i < 30; i++) s.x += 50 / 60.0, s.frame();
            CHECK(s.untouched() && s.x > 150 && s.x < 160, "(at 50 m/s, the next border of squares 5 m ahead)");
            const Pose before = s.out();
            viceGlideAllow(VICE_GLIDE_EVEN, 400);
            s.x += 50 / 60.0 + 0.85, s.z -= 0.05, s.lens = 56, s.frame();
            const Pose first = s.out();
            const float jump = airfx::length(between(before.at, first.at) - Vec{50 / 60.f, 0, 0});
            CHECK(!s.untouched() && g_glideBegun.load() == 1 && jump < 0.05f && near_(s.outLens(), 50, 0.2f) && s.rest(),
                  "a change of view the mod asked for: the picture goes on from where it was (%.3f m off), and nothing else in the frame is touched", jump);
            bool closer = true, sound_ = true, crossed = false;
            float left = s.off(), most = 0;
            Pose was = first;
            int frames = 1;
            while (!s.untouched() && frames < 200) {
                s.x += 50 / 60.0, s.frame(), frames++;
                const Pose p = s.out();
                closer = closer && s.off() <= left + 1e-3f, sound_ = sound_ && sound(p);
                most = std::max(most, airfx::length(between(was.at, p.at) - Vec{50 / 60.f, 0, 0}));
                crossed = crossed || p.at.sx != first.at.sx;
                left = s.off(), was = p;
            }
            CHECK(closer && sound_ && crossed && most < 0.08f, "it closes in on the new view over a border of squares, %.3f m a frame at most over the car's own", most);
            CHECK(near_(frames / 60.f, 0.45f * (0.75f + 0.85f / 12), 0.05f) && s.untouched(), "in %.2f s, and then the frame is the game's own again", frames / 60.f);
        }

        // the same frame again (the game is paused), another caller, a frame that is no camera's
        {
            viceGlideAllow(VICE_GLIDE_EVEN, 400);
            s.x += 2, s.frame();
            s.frame(), s.frame();
            const Pose mid = s.out();
            s.frame(0);
            CHECK(memcmp(&mid, g_frame, sizeof(mid)) == 0, "the game paused: the picture stays where it is");
            s.frame(1 / 60.0, g_image + kOtherCall);
            CHECK(s.untouched(), "another caller of the hand-off: left alone, even in a glide");
            s.frame();
            CHECK(!s.untouched(), "and the glide goes on");
            const float nan = NAN;
            Regs r{};
            r.rcx = reinterpret_cast<uint64_t>(g_frame);
            memcpy(g_frame, &nan, 4);
            uint8_t bad[sizeof(g_frame)];
            memcpy(bad, g_frame, sizeof(bad));
            go(&r, g_image + kManagerCall);
            CHECK(memcmp(bad, g_frame, sizeof(bad)) == 0, "a frame that is no camera's: left alone");
            for (int i = 0; i < 5; i++) s.frame();
            CHECK(s.untouched(), "and the glide is over with it");
        }

        // he no longer drives: two seconds on the frames aren't looked at any more
        {
            s.live = false;
            const uint32_t before = g_glideFrames.load();
            for (int i = 0; i < 110; i++) s.frame();
            const uint32_t while_ = g_glideFrames.load();
            for (int i = 0; i < 60; i++) s.frame();
            CHECK(while_ - before >= 110 && g_glideFrames.load() - while_ <= 12, "out of the car: looked at for two seconds more, then not");
            viceGlideAllow(VICE_GLIDE_EVEN, 400);
            s.x += 2, s.frame();
            CHECK(s.untouched(), "and nothing is glided then");
            const uint32_t counted = g_glideBegun.load();
            s.live = true;
            for (int i = 0; i < 10; i++) s.frame();
            CHECK(counted > 0 && g_glideBegun.load() == counted, "driving again: the glides so far are still counted (for the log), %u of them", counted);
        }

        // a slow glide, the slider at its most, over a long way: 2.25 s. He is out of the car on its first frame, so
        // the two seconds run out with the picture still on its way: it goes on to its end
        {
            viceGlideSet(1.5f);
            viceGlideAllow(VICE_GLIDE_EVEN, 400);
            s.x += 20, s.frame();
            s.live = false;
            float most = 0, last = s.off(), late = 0;
            int frames = 0;
            for (; frames < 400 && !s.untouched(); frames++) {
                s.frame();
                most = std::max(most, std::fabs(s.off() - last)), last = s.off();
                if (frames == 124) late = s.off();
            }
            CHECK(frames > 125 && frames < 140 && late > 0.05f && most < 0.3f && s.untouched(),
                  "a slow glide goes on past the two seconds, to its end: %.2f s, still %.2f m to go after 2.08 s, never more than %.2f m in a frame",
                  frames / 60.0, late, most);
            const uint32_t seen = g_glideFrames.load();
            for (int i = 0; i < 60; i++) s.frame();
            CHECK(g_glideFrames.load() - seen <= 1 && !g_glideOn.load(), "and once it is over the frames aren't looked at any more");
            viceGlideSet(0.45f);
            s.live = true;
            for (int i = 0; i < 10; i++) s.frame();
            CHECK(s.untouched(), "(driving again, at the usual length)");
        }

        // ---- the way into first person: the picture sets off for his eyes, and the script is told when to ask the game
        {
            // a car at (140, 40, 29) heading along x; his head 0.4 m left of its middle, 0.3 behind it, 0.6 up
            Pose car{};
            Craft::axes(car, 0, 0, 0), car.at = Craft::pack(140, 40, 29);
            memcpy(g_vehicle + kBody, &car, sizeof(car));
            g_headAt[0] = 139.7f, g_headAt[1] = 40.4f, g_headAt[2] = 29.6f, g_headThere = true;
            const Vec eyes{139.7f, 40.4f, 29.6f + kEyesUp};
            s.x = 134, s.y = 40, s.z = 31, s.pitch = -0.25f, s.lens = 50;  // the drift camera, 6 m behind
            for (int i = 0; i < 90; i++) s.frame();
            const uint32_t begun = g_glideBegun.load();
            CHECK(s.untouched(), "(the drift camera, and no glide under way)");
            g_headThere = false;
            CHECK(!viceGlideLead(g_vehicle), "the game doesn't say where his head is: no way in, the game is asked at once");
            g_headThere = true;
            CHECK(!viceGlideLead(nullptr), "no vehicle: no way in");
            const ULONGLONG since = g_testNow;
            CHECK(viceGlideLead(g_vehicle) && !viceGlideAsks(since), "his head is found: the picture sets off, and the game isn't asked yet");
            const auto gap = [&] { return airfx::length(world(s.out().at) - eyes); };
            bool nearer = true;
            float left = gap(), pace = 0, jolt = 0, fastest = 0;
            Pose was = s.out();
            int frames = 0, askAt = 0;
            const auto step = [&] {
                frames++;
                const Pose p = s.out();
                const float now = gap(), went = airfx::length(between(was.at, p.at)) * 60;
                nearer = nearer && now <= left + 1e-3f, jolt = std::max(jolt, std::fabs(went - pace)), fastest = std::max(fastest, went);
                left = now, pace = went, was = p;
            };
            while (!viceGlideAsks(since) && frames < 100) s.frame(), step();
            askAt = frames;
            const float atAsk = left;
            CHECK(askAt >= 8 && askAt <= 20 && atAsk > 1 && nearer && s.rest(), "the script is told to ask the game %d frames in, the picture %.2f m from his eyes by then", askAt, atAsk);
            // the script asks, and the game's change of view comes two frames later
            viceGlideAsked(250), viceGlideAllow(VICE_GLIDE_ARRIVE, 300);
            s.frame(), step(), s.frame(), step();
            const float before = left;
            CHECK(g_glideBegun.load() == begun && before < atAsk, "it goes on while the game hasn't changed yet (%.2f m to go)", before);
            s.x = double(eyes.x), s.y = double(eyes.y), s.z = double(eyes.z), s.pitch = 0, s.lens = 58;
            s.frame(), step();
            CHECK(g_glideBegun.load() == begun + 1 && g_glideLed.load() >= 1 && left < before && !s.untouched(), "the game's change of view: no jump, the picture is %.2f m from his eyes", left);
            while (!s.untouched() && frames < 200) viceGlideAllow(VICE_GLIDE_ARRIVE, 300), s.frame(), step();
            CHECK(nearer && jolt < 0.2f * fastest + 0.6f && s.untouched(), "one move from the drift camera into his eyes: %.2f s, %.0f m/s at its fastest, its speed never changing by more than %.1f m/s a frame",
                  frames / 60.f, fastest, jolt);

            // the game never changes its view: the script's word comes all the same, and the picture goes back out
            s.x = 134, s.y = 40, s.z = 31, s.pitch = -0.25f, s.lens = 50;
            for (int i = 0; i < 30; i++) s.frame();
            const ULONGLONG again = g_testNow;
            CHECK(viceGlideLead(g_vehicle), "(asked for again)");
            for (int i = 0; i < 20; i++) s.frame();
            CHECK(viceGlideAsks(again) && s.off() > 3, "on the way again: %.2f m in", s.off());
            viceGlideAsked(250);
            for (int i = 0; i < 16; i++) s.frame();
            const float held = s.off();
            for (int i = 0; i < 60; i++) s.frame();
            CHECK(held > 3 && s.untouched(), "the game's change never came: a quarter of a second on the picture goes back out to the view that is");
            // not wanted after all
            CHECK(viceGlideLead(g_vehicle), "(and again)");
            for (int i = 0; i < 6; i++) s.frame();
            const float in = s.off();
            viceGlideLeadOff();
            s.frame();
            CHECK(in > 0.2f && s.off() > 0.5f * in, "not wanted after all: the picture turns back from where it is");
            for (int i = 0; i < 60; i++) s.frame();
            CHECK(s.untouched(), "and is the game's own again");
            // the frames aren't seen (another camera mod took the call, say): no waiting
            g_testNow += 400;
            CHECK(!viceGlideLead(g_vehicle), "no frame seen for a while: no way in");
            for (int i = 0; i < 5; i++) s.frame();
            // the vehicle is gone on the way in
            CHECK(viceGlideLead(g_vehicle), "(and once more)");
            const ULONGLONG gone = g_testNow;
            for (int i = 0; i < 3; i++) s.frame();
            g_craftGone = true, g_quickThere = false;
            s.frame(), s.frame();
            CHECK(viceGlideAsks(gone), "the vehicle can't be read any more: the script is told to ask at once");
            g_craftGone = false, g_quickThere = true;
            viceGlideLeadOff();
            for (int i = 0; i < 60; i++) s.frame();
        }

        // ---- flying: first person asked for by the mod goes the same way, and the air camera let go is glided over
        {
            const auto mode_ = [](int32_t m) { memcpy(g_view + kViewMode, &m, 4); };
            const auto asked = [] { int32_t r; memcpy(&r, g_view + kViewRequest, 4); return r; };
            g_fed = false;
            c.kind = 1, c.extra.clear(), c.ms = s.ms + 100, c.say();
            c.fly(4, 28);
            CHECK(g_flight.on && !c.untouched() && g_share.load() > 0.9f, "(flying again, the air camera up)");
            // his head: 0.5 m ahead of the aircraft's middle, 0.8 up
            const auto head = [&] { g_headAt[0] = float(c.x + 0.5), g_headAt[1] = float(c.y), g_headAt[2] = float(c.z + 0.8); };
            head();
            c.extra = ",\"first\":1";
            int frames = 0;
            while (asked() != 2 && frames < 60) head(), c.frame(28), frames++;
            CHECK(frames >= 8 && frames <= 40 && g_viewing.asked, "first person wanted in the air: the game is asked %d frames later, the picture on its way by then", frames);
            const float before = c.dist();
            Pose p;
            memcpy(&p, g_frame, sizeof(p));
            const float pushed = airfx::length(between(c.game.at, p.at));
            CHECK(pushed > 2 && g_glideAllow.load() > g_testNow && g_glideShape.load() == VICE_GLIDE_ARRIVE, "%.1f of the %.1f m to the aircraft gone, and the game's cut may be glided over", pushed, before);
            mode_(2), c.camDist = -0.5f;
            const uint32_t begun = g_glideBegun.load();
            c.frame(28);
            CHECK(g_glideBegun.load() == begun + 1 && !c.untouched(), "the game's cut into the cockpit: glided over");
            c.fly(1.5, 28);
            CHECK(c.untouched(), "and then first person is the game's own");
            // given back
            c.extra.clear();
            int back = 0;
            while (asked() != 0 && back < 30) c.frame(28), back++;
            CHECK(asked() == 0 && g_glideShape.load() == VICE_GLIDE_LEAVE && g_glideAllow.load() > g_testNow, "given back: third person asked for, and that cut may be glided over");
            mode_(0), c.camDist = 10;
            const uint32_t out = g_glideBegun.load();
            c.frame(28);
            CHECK(g_glideBegun.load() == out + 1 && !c.untouched(), "the game's cut back out: glided over");
            c.fly(4, 28);
            // out of the aircraft with the air camera up
            const uint32_t land_ = g_glideBegun.load();
            g_flies = false;
            int waited = 0;
            while (g_flight.on && waited < 30) c.frame(28), waited++;
            CHECK(!g_flight.on && g_glideShape.load() == VICE_GLIDE_EVEN && g_glideAllow.load() > g_testNow, "out of the aircraft: the air camera is let go, and that cut may be glided over");
            c.frame(28);
            CHECK(g_glideBegun.load() == land_ + 1 && !c.untouched(), "from the air camera's picture to the game's own: glided over");
            c.fly(1.5, 28);
            CHECK(c.untouched(), "and then it is the game's own");
            g_flies = true;
            c.kind = 0, c.say(), g_testNow += 1200, scriptTick(g_testNow);
        }

        // ---- the game's own camera while flying, and then first person. His log, Jan 1, 4:03 AM: two seconds after the air
        // camera was switched off at the most it came up whole for the three frames before first person was there (5.6 m
        // back in one frame), and then the game's first person looked 7 degrees elsewhere on its first frame than on its
        // second, which swung the picture 2.9 m in one frame and had it turn for seven more.
        {
            const auto mode_ = [](int32_t m) { memcpy(g_view + kViewMode, &m, 4); };
            const auto asked = [] { int32_t r; memcpy(&r, g_view + kViewRequest, 4); return r; };
            ULONGLONG next = 0;
            double v = 17, fps = 47;
            Pose was{}, is{};
            Vec goes{}, turns{};
            float jolt = 0, twist = 0;
            // One frame, and the script whenever its own wait is over; how evenly the picture goes
            const auto run = [&] {
                g_headAt[0] = float(c.x + 0.5), g_headAt[1] = float(c.y), g_headAt[2] = float(c.z + 0.8), g_headThere = true;
                c.frame(v, 0, 1 / fps);
                if (g_testNow >= next) next = g_testNow + scriptTick(g_testNow);
                memcpy(&is, g_frame, sizeof(is));
                const Vec to = between(was.at, is.at) * float(fps), by = turning(was, is, float(1 / fps));
                jolt = std::max(jolt, airfx::length(to - goes)), twist = std::max(twist, airfx::length(by - turns));
                was = is, goes = to, turns = by;
            };
            const auto fly = [&](double seconds) { for (int i = 0; i < int(seconds * fps); i++) run(); };
            const auto level = [&] { jolt = twist = 0; };
            g_fed = false, g_flies = true;
            const float seconds = g_glideSeconds.load();
            viceGlideSet(0.55f);
            struct Case { double v, fps, away; int late; } const cases[] = {{17, 47, 0.9, 3}, {17, 47, 5, 3}, {60, 47, 3, 1}, {40, 60, 1.5, 4}, {17, 30, 5, 2}};
            for (const Case& t : cases) {
                v = t.v, fps = t.fps;
                mode_(0), c.camDist = 17, c.camPitch = -4 * kDeg, c.kind = 1, c.extra.clear(), c.ms = s.ms = std::max(c.ms, s.ms) + 5000, c.say();
                fly(4);
                CHECK(g_flight.on && g_share.load() > 0.95f && !c.untouched(), "(flying at %.0f m/s, the air camera up)", v);
                c.kind = 0;
                fly(t.away);
                CHECK(!g_flight.on && c.untouched(), "the game's own camera for %.1f s", t.away);
                const uint32_t led = g_glideLed.load(), begun = g_glideBegun.load();
                level(), c.kind = 1, c.extra = ",\"first\":1";
                int n = 0;
                while (asked() != 2 && n++ < 60) run();
                const float gone = airfx::length(between(c.game.at, is.at));
                for (int i = 0; i < t.late; i++) run();
                CHECK(n < 50 && gone > 5 && g_tally.by[PLACED].load() == 0 && g_tally.by[FIRST_PERSON].load() > 5,
                      "first person: the picture sets off from the game's own camera (%.1f m in as the game is asked), and the air camera stays away", double(gone));
                mode_(2), c.camDist = -0.5f, c.camPitch = 4 * kDeg, c.camYaw = 2 * kDeg;
                run(), c.camPitch = -4 * kDeg, c.camYaw = 0;
                fly(1.2);
                // (a way off and in gently changes its pace by no more than this a frame)
                const float T = glidefx::leadTime(0.55f, 17), even = 6 * 17 / (T * T) / float(fps);
                CHECK(g_glideLed.load() == led + 1 && g_glideBegun.load() == begun + 1 && jolt < even && twist < 0.5f && c.untouched(),
                      "and is at his eyes in one even move: its going changed by %.1f m/s a frame at the most (%.1f), its turning by %.2f radians a second",
                      double(jolt), double(even), double(twist));
                mode_(0), c.camDist = 17, c.extra.clear(), c.kind = 0;
                fly(2);
            }
            // (first person that never comes: the air camera comes up after all)
            v = 17, fps = 47, c.kind = 1, c.extra = ",\"first\":1", level();
            fly(1.2);
            const uint32_t early = g_tally.by[PLACED].load();
            fly(2);
            CHECK(early == 0 && g_share.load() > 0.95f && jolt < 12, "first person never comes: the picture goes back out, and the air camera comes up after a second and a half");
            // (switched off and on again within two seconds: it comes up as it does on any flight)
            c.extra.clear(), c.kind = 0;
            fly(1);
            c.kind = 1, level();
            for (int i = 0; i < 20 && !g_flight.on; i++) run();
            run(), run();
            const float share = g_share.load();
            fly(2);
            CHECK(share < 0.1f && g_share.load() > 0.95f && jolt < 2, "the air camera switched off and on again within a second: it eases in from the game's own picture (%.1f m/s a frame at the most)", double(jolt));
            viceGlideSet(seconds);
            c.kind = 0, c.say(), g_testNow += 1200, scriptTick(g_testNow);
            c.camDist = 10, s.ms = std::max(c.ms, s.ms) + 100;
        }

        // ---- what it costs
        {
            const int kN = 40000, kGoes = 5;
            Regs r{};
            r.rcx = reinterpret_cast<uint64_t>(g_frame);
            s.frame();
            double best = 1e9;
            uint32_t ms = s.ms;
            for (int n = 0; n < kGoes; n++) {
                const int64_t t0 = perfNow();
                for (int i = 0; i < kN; i++) {
                    put(kGameMs, ms += 16), memcpy(g_frame, &s.game, sizeof(Pose)), memcpy(g_frame + kLens, &s.lens, 4);
                    go(&r, g_image + kManagerCall);
                }
                best = std::min(best, double(perfNow() - t0) / 10 / kN);
            }
            printf("     a frame while he drives: %.3f us (this machine, Linux)\n", best);
            CHECK(best < 1, "the glide's look at a frame: under a microsecond");
            // and its word in the log, once a minute while there is something to say
            g_logged.clear();
            g_testNow += 61000, scriptTick(g_testNow);
            CHECK(has(g_logged, "the glide between views:") && has(g_logged, "ways into first person"), "the log says what there was");
            g_logged.clear();
            g_testNow += 61000, scriptTick(g_testNow);
            CHECK(g_logged.empty(), "and nothing when there was nothing");
        }
        // ---- he looks behind with R3, and it is the game that turns the view, in one frame. Claus, Jan 1: "the reverse camera
        // is too aggressive of a switch. It needs to be smoother. And then once you're done holding R3, it should instantly
        // come back and recenter smoothly."
        {
            const auto mode_ = [](int32_t m) { memcpy(g_view + kViewMode, &m, 4); };
            const float seconds = g_glideSeconds.load();
            viceGlideSet(0.55f);
            Pose was{}, is{};
            Vec turns{};
            float spin = 0, twist = 0, first = 0, least = 0, aside = 0;  // degrees a second, and from one frame to the next
            bool fresh = true;
            double fps = 50;
            const auto level = [&] { spin = twist = first = aside = 0, least = 1e9f; };
            const auto see = [&] {
                memcpy(&is, g_frame, sizeof(is));
                const Vec by = turning(was, is, float(1 / fps));
                if (!fresh) {
                    spin = std::max(spin, airfx::length(by) * 57.3f), twist = std::max(twist, airfx::length(by - turns) * 57.3f);
                    if (!(first > 0)) first = degreesBetween(was.forward.vec(), is.forward.vec());
                }
                was = is, turns = by, fresh = false;
            };
            const auto logs = [&] { g_testNow += 20, scriptTick(g_testNow); };

            // (1) from the seat, at 30 m/s: the camera turns about where it is
            for (const int late : {1, 3, 8}) {
                third(), s.pitch = -3 * kDeg, s.yaw = 0, fresh = true;
                const auto run = [&](int n) { for (int i = 0; i < n; i++) s.x += 30 / fps, s.frame(1 / fps), see(); };
                run(60), logs(), g_logged.clear();
                const uint32_t begun = g_glideBegun.load();
                level(), viceGlideR3(true, false, true);
                run(late), s.yaw = 180 * kDeg, run(1);
                const float off = degreesBetween(s.game.forward.vec(), is.forward.vec()), hop = first;
                int there = 1;
                bool right = false;
                while (!s.untouched() && there < 200) {
                    run(1), there++;
                    right = right || is.forward.y < -0.9f;  // (heading along x: to his right is -y)
                }
                CHECK(g_glideBegun.load() == begun + 1 && off > 165 && hop < 3 && right && there >= 45 && there <= 56 && spin < 330 && twist < 45 &&
                          std::fabs(s.off()) < 1e-3f,
                      "R3 held in the seat, the game's cut %d frames after it: the picture turns round over the right shoulder in %.2f s, "
                      "%.0f degrees a second at the most, %.1f on its first frame, and that changes by %.0f a frame", late, there / fps, double(spin), double(hop), double(twist));
                run(70);
                CHECK(s.untouched(), "and then it is the game's own view behind, for as long as he holds it");
                level(), viceGlideR3(false, false, true);
                run(late), s.yaw = 0;
                int back = 0;
                right = false;
                do run(1), back++, right = right || is.forward.y < -0.9f; while (!s.untouched() && back < 200);
                CHECK(g_glideBegun.load() == begun + 2 && right && back >= 38 && back <= 48 && spin < 390 && twist < 55,
                      "let go of: back the way it came, from that very frame on, in %.2f s (%.0f degrees a second at the most, changing by %.0f a frame)",
                      back / fps, double(spin), double(twist));
                run(70), logs();
                CHECK(has(g_logged, "R3 held, the view from inside: the picture turned ") && has(g_logged, "R3 let go of, the view from inside: the picture turned ") &&
                          !has(g_logged, "wasn't even"),
                      "and the log has both, and nothing against them");
            }
            // (2) let go of before it is round: it slows, and turns back
            {
                const auto run = [&](int n) { for (int i = 0; i < n; i++) s.x += 30 / fps, s.frame(1 / fps), see(); };
                for (const int held : {3, 12, 25, 40}) {
                    s.yaw = 0, fresh = true, run(80), level();
                    viceGlideR3(true, false, true), run(1), s.yaw = 180 * kDeg, run(held);
                    viceGlideR3(false, false, true), run(1), s.yaw = 0;
                    const Pose at = is;
                    float most = 0;
                    int n = 0;
                    do run(1), n++, most = std::max(most, degreesBetween(at.forward.vec(), is.forward.vec())); while (!s.untouched() && n < 200);
                    printf("     let go of %.2f s after R3: home in %.2f s, %.0f degrees a second at the most, changing by %.0f a frame\n",
                           held / fps, n / fps, double(spin), double(twist));
                    CHECK(n < 56 && spin < 420 && twist < 70 && s.untouched(), "held for %d frames only: it turns back smoothly", held);
                }
            }
            // (3) the press that is kept from the game (the drift camera turns by itself), and the game's own camera: a cut stays one
            for (const int whose : {0, 3}) {
                s.yaw = 0, fresh = true;
                for (int i = 0; i < 60; i++) s.frame();
                const uint32_t begun = g_glideBegun.load();
                viceGlideR3(true, whose == 0, whose == 0);
                s.frame(), s.yaw = 180 * kDeg, s.frame();
                CHECK(s.untouched() && g_glideBegun.load() == begun, whose ? "the game's own camera: its look behind is its own" : "a press the mod keeps for the drift camera says nothing about the game's cuts");
                for (int i = 0; i < 90; i++) s.frame();
                viceGlideR3(false, whose == 0, whose == 0);
                s.frame(), s.yaw = 0, s.frame();
                CHECK(s.untouched() && g_glideBegun.load() == begun, "let go of: the same");
                for (int i = 0; i < 30; i++) s.frame();
            }
            // (4) R3, and the game doesn't look behind (a scene, a gun out): nothing is glided, now or later
            {
                const uint32_t begun = g_glideBegun.load();
                viceGlideR3(true, false, true);
                for (int i = 0; i < 40; i++) s.frame();
                s.yaw = 180 * kDeg, s.frame();
                CHECK(s.untouched() && g_glideBegun.load() == begun, "a cut that comes two thirds of a second after the button is none of R3's");
                viceGlideR3(false, false, true);
                for (int i = 0; i < 40; i++) s.frame();
                s.yaw = 0, s.frame();
                CHECK(s.untouched() && g_glideBegun.load() == begun, "nor after it is let go of");
            }
            // (5) as long as the mod says it takes
            for (const float says : {0.f, 1.5f, 0.5f, 99.f, std::nanf("")}) {
                viceGlideFlips(says, says);
                s.yaw = 0, fresh = true;
                for (int i = 0; i < 60; i++) s.frame(1 / fps);
                viceGlideR3(true, false, true), s.yaw = 180 * kDeg;
                int n = 0;
                do s.frame(1 / fps), n++; while (!s.untouched() && n < 400);
                const double own = 0.55 * 1.75, want = says > 0 ? std::min(double(says), 4.0) : own;  // (not a number: as if it had said nothing)
                CHECK(std::fabs(n / fps - want) < 0.06, "the mod says %.1f s: it takes %.2f", double(says), n / fps);
                viceGlideR3(false, false, true), s.yaw = 0;
                n = 0;
                do s.frame(1 / fps), n++; while (!s.untouched() && n < 400);
                CHECK(std::fabs(n / fps - (says > 0 ? want : own * 0.85)) < 0.06, "and back in %.2f", n / fps);
            }
            viceGlideFlips(0, 0);

            // (6) round an aircraft, with the air camera up: 10 m off and 17
            g_fed = false, g_flies = true;
            for (const float off : {10.f, 17.f}) for (const double speed : {0.0, 28.0, 80.0}) {
                mode_(0), c.camDist = off, c.camPitch = -4 * kDeg, c.camYaw = 0, c.kind = 1, c.extra.clear(), c.ms = s.ms = std::max(c.ms, s.ms) + 5000;
                c.looking = false, c.say(), fresh = true;
                const auto run = [&](int n) {
                    for (int i = 0; i < n; i++) {
                        viceGlideLive(2000), c.frame(speed, 0, 1 / fps), see();
                        const airfx::Picture p = c.shows();
                        least = std::min(least, p.dist);
                        aside = std::max(aside, std::acos(std::clamp(airfx::dot(is.forward.vec(), between(is.at, reinterpret_cast<const Pose*>(g_vehicle + kBody)->at) *
                                                                                    (1 / std::max(p.dist, 0.1f))), -1.f, 1.f)) * 57.3f);
                    }
                };
                run(200);
                CHECK(g_share.load() > 0.95f && !c.untouched(), "(the air camera up, %.0f m behind at %.0f m/s)", double(off), speed);
                logs(), g_logged.clear(), level(), run(1);
                const float rests = least, looks = aside;
                const uint32_t begun = g_glideBegun.load();
                level(), viceGlideR3(true, false, false), c.looking = true;
                run(1), c.camYaw = 180 * kDeg, c.say(), run(1);
                const float away = degreesBetween(c.game.forward.vec(), is.forward.vec()), hop = first;
                run(70);
                const float left = degreesBetween(c.game.forward.vec(), is.forward.vec());  // (the air camera looks down a little less)
                CHECK(g_glideBegun.load() == begun + 1 && away > 150 && hop < 4 && spin < 340 && twist < 50 && least > 0.9f * std::min(rests, off) && aside < looks + 8 && left < 8,
                      "R3 held: the picture goes round the aircraft, never nearer than %.1f m, the aircraft within %.0f degrees of its middle (%.0f before); "
                      "%.0f degrees a second at the most, changing by %.0f a frame", double(least), double(aside), double(looks), double(spin), double(twist));
                level(), viceGlideR3(false, false, false);
                run(1), c.camYaw = 0, c.looking = false, run(1), c.say();
                run(60);
                const float round = spin, jerk = twist, near0 = least, aside0 = aside;
                run(200);
                CHECK(g_glideBegun.load() == begun + 2 && round < 400 && jerk < 60 && spin < 400 && twist < 60 && near0 > 0.9f * std::min(rests, off) && aside0 < looks + 8 && g_share.load() > 0.95f,
                      "let go of: round and behind it again (%.0f degrees a second, changing by %.0f a frame), and the air camera takes over", double(round), double(jerk));
                logs();
                CHECK(has(g_logged, "R3 held, an aircraft's camera: the picture turned ") && has(g_logged, "R3 let go of, an aircraft's camera: "), "both in the log");
            }
            viceGlideSet(seconds);
            c.kind = 0, c.looking = false, c.camYaw = 0, c.say(), g_testNow += 1200, scriptTick(g_testNow);
            c.camDist = 10, s.ms = std::max(c.ms, s.ms) + 100, s.yaw = s.pitch = 0;
        }

        // ---- the drift camera as it comes in (ViceFlight.h): whole, on one frame, and that frame glided over here;
        // and for a moment the finished frame is put right, where the game shows something else than that camera.
        // His word, Dec 31, 5:06 PM, on getting into a car from the foot camera: "the foot to drift isnt smooth
        // enought yet". The stand-in game below does what the real one may do as he sits down: it goes from its
        // walker's camera to its vehicle's over a second, on a frame of its own making.
        {
            struct View {
                double x = 0, y = 0, z = 0;
                float yaw = 0, pitch = 0, lens = 50;
            };
            const auto pose = [](const View& v) {
                Pose p{};
                Craft::axes(p, v.yaw, v.pitch, 0);
                p.at = Craft::pack(v.x, v.y, v.z);
                return p;
            };
            const auto mix = [](const View& a, const View& b, double k) {
                View v;
                v.x = a.x + (b.x - a.x) * k, v.y = a.y + (b.y - a.y) * k, v.z = a.z + (b.z - a.z) * k;
                v.yaw = a.yaw + (b.yaw - a.yaw) * float(k), v.pitch = a.pitch + (b.pitch - a.pitch) * float(k);
                v.lens = a.lens + (b.lens - a.lens) * float(k);
                return v;
            };
            const auto soft = [](double u) { return u = std::clamp(u, 0.0, 1.0), u * u * (3 - 2 * u); };
            struct Said {
                bool arrives = false, watch = false, whole = true;
                float times = 2;
                Vec goes{};
            };
            uint32_t ms = s.ms + 20000;
            double carry = 0;
            // One frame. GAME: the frame the game hands on. OURS: the drift camera's, when it placed itself for this
            // frame, with what it says of it. SHOWN: the gameplay director's own frame (GAME's, unless a scene shows).
            const auto frame = [&](const View& game, const View* ours, Said said = Said(), const View* shown = nullptr) {
                carry += 1000 / 60.0;
                const auto whole = uint32_t(carry);
                carry -= whole, ms += whole, g_testNow += whole;
                put(kGameMs, ms), put(kGameStep, float(1 / 60.0));
                viceGlideLive(2000);
                if (ours) {
                    ViceChaseFrame c{};
                    const Pose p = pose(*ours);
                    memcpy(c.pose, &p, sizeof(p));
                    c.lens = ours->lens, c.ms = ms, c.whole = said.whole, c.arrives = said.arrives, c.watch = said.watch;
                    c.times = said.times, c.goes[0] = said.goes.x, c.goes[1] = said.goes.y, c.goes[2] = said.goes.z;
                    viceChaseFrame(c);
                }
                const Pose g = pose(game), d = pose(shown ? *shown : game);
                memcpy(g_director + kDirectorFrame, &d, sizeof(d));
                memcpy(g_frame, &g, sizeof(g)), memcpy(g_frame + kLens, &game.lens, 4);
                Regs r{};
                r.rcx = reinterpret_cast<uint64_t>(g_frame);
                go(&r, g_image + kManagerCall);
                Pose out;
                memcpy(&out, g_frame, sizeof(out));
                return out;
            };
            const auto lensOut = [] {
                float l;
                return memcpy(&l, g_frame + kLens, 4), l;
            };
            // The car stands at (300, 80, 30), its nose along +y. The game's walker's camera is at his shoulder by the
            // door and drifts on; its vehicle camera is 6.5 m behind the car; the drift camera 5.5 m behind and lower,
            // and swings a little round the car as it comes.
            const View walker{298.3, 77.6, 31.5, 0.954f, -0.15f, 50}, vehicle{300, 73.5, 31.9, 1.5708f, -0.18f, 50};
            const auto walks = [&](double t) {  // the walker's camera goes on at 1.2 m/s, and turns a little
                View v = walker;
                v.x += 0.9 * t, v.y -= 0.8 * t, v.yaw += float(0.3 * t);
                return v;
            };
            const auto drift = [&](double t) {  // t: seconds since it came
                View v;
                const double round = 0.5 * (1 + 3.95 * t) * std::exp(-3.95 * t);  // (as its swing goes: radians round the car)
                v.x = 300 - 5.5 * std::sin(round), v.y = 80 - 5.5 * std::cos(round), v.z = 31.6;
                v.yaw = float(1.5708 - round), v.pitch = -0.16f, v.lens = 62;  // (it looks at the car)
                return v;
            };
            struct Went {
                float most = 0, jolt = 0, turn = 0, lensJump = 0;  // metres a frame; the most that changed; degrees a frame
                float atCome = 0, joltAtCome = 0;                   // the step on the frame it came, and how that differs from the frame before
                int frames = 0, shows = 0;
                bool there = false, sound_ = true;
            };
            // GAME(t, ours): the frame the game hands on at t seconds after the drift camera came (it is given the
            // drift camera's frame, to show or not). Until it comes the game shows its walker's camera.
            const auto run = [&](const std::function<View(double, const View&)>& game, double seconds = 3.5, Said first = Said(),
                                 double swapAt = -1) {
                Went w;
                const uint32_t shows = g_shows.load();
                Pose was{};
                Vec step{};
                float lensWas = 50;
                for (int i = -40; i < int(seconds * 60); i++) {
                    const double t = (i + 1) / 60.0;
                    Pose out;
                    if (i < 0) {
                        out = frame(walks(t), nullptr);
                    } else {
                        const View ours = drift(t);
                        Said said = first;
                        said.arrives = i == 0, said.watch = swapAt >= 0 && std::fabs(t - swapAt) < 0.5 / 60;
                        if (i > 0) said.times = 1;
                        out = frame(game(t, ours), &ours, said);
                        w.there = memcmp(&out, &(const Pose&)pose(ours), sizeof(Pose)) == 0 && lensOut() == 62;
                    }
                    if (i > -40) {
                        const Vec now = between(was.at, out.at);
                        const float change = airfx::length(now - step);
                        if (i > -39) {
                            if (i >= 0) w.jolt = std::max(w.jolt, change), w.most = std::max(w.most, airfx::length(now));
                            if (i == 0) w.atCome = airfx::length(now), w.joltAtCome = change;
                        }
                        if (i >= 0) w.turn = std::max(w.turn, std::acos(std::clamp(airfx::dot(was.forward.vec(), out.forward.vec()), -1.f, 1.f)) * 57.29578f);
                        if (i >= 0) w.lensJump = std::max(w.lensJump, std::fabs(lensOut() - lensWas));
                        step = now;
                    }
                    was = out, lensWas = lensOut(), w.sound_ = w.sound_ && sound(out), w.frames++;
                }
                w.shows = int(g_shows.load() - shows);
                // (let it rest: the next run begins fresh; and the script says what there was)
                g_testNow += 3000, ms += 3000;
                scriptTick(g_testNow);
                return w;
            };
            const auto say = [](const char* what, const Went& w) {
                printf("     %s: %.3f m on the frame it came (%.3f m other than the frame before), %.3f m a frame at the most, "
                       "its step changes by %.4f m at the most, %.2f degrees a frame, the lens by %.2f a frame; %d frames put right\n",
                       what, w.atCome, w.joltAtCome, w.most, w.jolt, w.turn, w.lensJump, w.shows);
            };
            Said in;
            in.times = 2;

            // (1) the game shows the drift camera from the frame it came
            g_logged.clear();
            const Went plain = run([](double, const View& ours) { return ours; }, 3.5, in);
            say("the game shows the drift camera at once", plain);
            // (the walker's camera went 1.2 m/s: 0.02 m a frame, and the picture goes on at that; a glide of 2.5 m in
            // about a second on top never does more than 0.07 m in a frame, and changes by under a centimetre)
            CHECK(plain.joltAtCome < 0.004f && plain.atCome > 0.012f && plain.atCome < 0.03f,
                  "the drift camera comes in whole, 2.5 m from the picture: on that frame the picture goes on as it went (%.3f m, %.4f other than the frame before)",
                  plain.atCome, plain.joltAtCome);
            // (the drift camera's own swing round the car is in it: 4 m/s at the most, and off at 40 m/s/s)
            CHECK(plain.most < 0.1f && plain.jolt < 0.012f && plain.turn < 1.2f && plain.lensJump < 0.5f && plain.sound_,
                  "and glides over to it: never more than %.3f m in a frame, its step never changes by more than %.4f m, "
                  "%.2f degrees a frame, the lens %.2f", plain.most, plain.jolt, plain.turn, plain.lensJump);
            CHECK(plain.there && plain.shows == 0, "then the frame is the drift camera's own, to the last bit; nothing was put right, for nothing was wrong");
            CHECK(has(g_logged, "the drift camera came in whole: the picture was 2.") && has(g_logged, "(2.0 times the usual") &&
                      has(g_logged, "  on 0 of the") && has(g_logged, "the game first showed the drift camera's by itself on frame 0") &&
                      has(g_logged, "frames -8 to 15") && has(g_logged, "| 0.00= ") && has(g_logged, "* ") &&
                      !has(g_logged, "wasn't even"),
                  "the log has it, frame by frame, from eight frames before it came");

            // (2) the game goes from its walker's camera to its vehicle's over a second, on a frame of its own, and
            // shows the drift camera only when that is done (it would hop to it then)
            const auto blends = [&](double t, const View& ours) { return t < 1 ? mix(walks(t), vehicle, soft(t)) : ours; };
            viceChaseShow(false);
            const Went bare = run(blends, 3.5, in);
            viceChaseShow(true);
            g_logged.clear();
            const Went put_ = run(blends, 3.5, in);
            say("the game blends its own cameras for a second, the frame left as it comes", bare);
            say("the same, the frame put right", put_);
            CHECK(bare.jolt > 0.05f, "(left as it comes, that shows: the picture's step changes by %.3f m in a frame)", bare.jolt);
            CHECK(put_.shows >= 58 && put_.shows <= 61 && put_.jolt < 0.012f && put_.most < 0.1f && put_.joltAtCome < 0.004f &&
                      put_.there && put_.sound_,
                  "put right on the %d frames the game showed its own: the same glide as with nothing wrong (%.4f m, %.3f m a frame)",
                  put_.shows, put_.jolt, put_.most);
            CHECK(std::fabs(put_.most - plain.most) < 0.002f && std::fabs(put_.jolt - plain.jolt) < 0.001f, "to the millimetre the same");
            CHECK(has(g_logged, "  on 59 of the") && has(g_logged, "and the drift camera's was put in; the game first showed the drift camera's by itself on frame 59") &&
                      has(g_logged, "| 2.5") && has(g_logged, "the game showed it by itself from then on"),
                  "and the log says what the game did there");

            // (3) the game shows the drift camera at first, then changes its follow camera 0.3 s later and goes over
            // from the old one's own frame to the new one's in a second (the old one isn't the drift camera's any more)
            const auto swaps = [&](double t, const View& ours) {
                return t < 0.3 || t >= 1.3 ? ours : mix(walks(t), ours, soft(t - 0.3));
            };
            viceChaseShow(false);
            const Went bare2 = run(swaps, 3.5, in, 0.3);
            viceChaseShow(true);
            g_logged.clear();
            const Went put2 = run(swaps, 3.5, in, 0.3);
            say("the game changes its follow camera 0.3 s in, the frame left as it comes", bare2);
            say("the same, the frame put right", put2);
            CHECK(bare2.jolt > 0.3f, "(left as it comes: back to the walker's camera in one frame, %.2f m)", bare2.jolt);
            CHECK(put2.shows >= 55 && std::fabs(put2.jolt - plain.jolt) < 0.001f && std::fabs(put2.most - plain.most) < 0.002f && put2.there,
                  "put right: the same glide again (%d frames put right)", put2.shows);
            CHECK(has(g_logged, "The game changed its follow camera under it on frame 17."), "the log says when the game changed its camera");

            // (4) the same change of follow camera long after it came (no glide under way, the frame no longer looked at)
            {
                View ours = drift(9);
                for (int i = 0; i < 300; i++) frame(ours, &ours);
                const uint32_t shows = g_shows.load();
                float worst = 0;
                Pose was = frame(ours, &ours);
                g_logged.clear();
                for (int i = 0; i < 120; i++) {
                    Said said;
                    said.watch = i == 0, said.times = 1;
                    const View game = i < 60 ? mix(walks(1), ours, soft(i / 60.0)) : ours;
                    const Pose out = frame(game, &ours, said);
                    worst = std::max(worst, airfx::length(between(was.at, out.at)));
                    was = out;
                }
                CHECK(worst < 0.0025f && g_shows.load() - shows >= 55, "the game changes its follow camera while he drives: the frame is put right, the picture doesn't move (%.4f m)", worst);
                for (int i = 0; i < 120; i++) frame(ours, &ours);
                g_testNow += 100, scriptTick(g_testNow);
                CHECK(has(g_logged, "the game changed its follow camera under the drift camera") && has(g_logged, "  on 60 of the") &&
                          has(g_logged, "by itself on frame 60") && has(g_logged, "the picture went 0.000 m and turned 0.0"),
                      "and the log says so");
            }

            // (4b) the third of a second before it comes: as he sits down the game goes from its walker's camera to
            // its vehicle's, and the drift camera isn't up yet. Here that is a hop of half a metre, a fifth of a second
            // before the drift camera comes. The script has said by then that he uses a vehicle (ViceUnleashed.cpp,
            // usesTick): the hop is glided over, and the drift camera comes in on top of that glide.
            {
                const auto hop = [&](bool told, bool& there) {
                    float jolt = 0;
                    Pose was{};
                    Vec step{};
                    there = false;
                    for (int i = -40; i < 240; i++) {
                        const double t = (i + 1) / 60.0;
                        if (told && i == -15) viceGlideAllow(VICE_GLIDE_EVEN, 1200);
                        Pose out;
                        if (i < 0) {
                            View v = walks(t);
                            if (i >= -12) v.x -= 0.3, v.y -= 0.3, v.z += 0.15;
                            out = frame(v, nullptr);
                        } else {
                            const View ours = drift(t);
                            Said said = in;
                            said.arrives = i == 0;
                            if (i > 0) said.times = 1;
                            out = frame(ours, &ours, said);
                            there = memcmp(&out, &(const Pose&)pose(ours), sizeof(Pose)) == 0;
                        }
                        const Vec now = between(was.at, out.at);
                        if (i > -39) jolt = std::max(jolt, airfx::length(now - step));
                        step = now, was = out;
                    }
                    g_testNow += 3000, ms += 3000;
                    scriptTick(g_testNow);
                    return jolt;
                };
                bool there = false, thereTold = false;
                const float bare3 = hop(false, there), told = hop(true, thereTold);
                printf("     the game's camera hops 0.45 m a fifth of a second before the drift camera comes: the picture's step "
                       "changes by %.3f m left as it is, by %.4f m with the script's word that he uses a vehicle\n", bare3, told);
                CHECK(bare3 > 0.4f && there, "(left as it is, the hop shows: %.2f m in one frame)", bare3);
                CHECK(told < 0.012f && thereTold, "with the script's word that he uses a vehicle it is glided over, and the drift camera "
                      "comes in on top of that glide: the picture's step never changes by more than %.4f m", told);
            }

            // (4c) He turns the view with the stick in the first second, while a change of view is still glided over
            // (usesTick). His log, Jan 1, 2:46 AM, on a jet ski: the camera went round so fast that frame after frame of
            // it was taken for a change of view. The picture stood still, and then all of that way went by in one frame,
            // 58 degrees of it. It is the drift camera on every one of those frames: no change of view at all.
            // TURNS: he turns the view already as it comes, at 2.5 radians a second. TAKES: the drift camera goes on at
            // that (orbitfx.h); otherwise it comes in at rest, and the picture is left to slow down.
            {
                struct Even { float jolt = 0, twist = 0, most = 0, lag = 0; int glides = 0; bool there = false; };
                const auto looks = [&](double arm, double pace, double turns, bool takes) {
                    Even e;
                    Pose was{}, camWas{};
                    Vec going{}, turning_{}, camGoing{}, camTurning{};
                    double round = turns > 0 ? -turns * 41 / 60.0 : 0, rate = turns;
                    const auto orbit = [&](double back, double up, float lens) {
                        View v;
                        v.yaw = float(1.5708 + round), v.pitch = -0.16f, v.lens = lens;
                        v.x = 300 - back * std::cos(v.yaw), v.y = 80 - back * std::sin(v.yaw), v.z = 30 + up;
                        return v;
                    };
                    const uint32_t begun = g_glideBegun.load();
                    for (int i = -40; i < 200; i++) {
                        const double t = (i + 1) / 60.0;
                        if (i == -5) viceGlideAllow(VICE_GLIDE_EVEN, 1200);
                        if (turns == 0) rate += ((t > 0.3 && t < 0.8 ? pace : 0) - rate) * (1 - std::exp(-1 / 60.0 / 0.05));
                        else if (i == 0 && !takes) rate = 0;
                        else if (i > 0) rate *= std::exp(-1 / 60.0 / 0.25);
                        round += rate / 60;
                        const View game = orbit(arm + 1, 1.9, 50), ours = orbit(arm, 1.6, 62);
                        Said said = in;
                        said.arrives = i == 0;
                        if (i > 0) said.times = 1;
                        const Pose own = pose(ours);
                        said.goes = {float(-rate * (ours.y - 80)), float(rate * (ours.x - 300)), 0};
                        const Pose cam = i < 0 ? pose(game) : own;
                        const Pose out = i < 0 ? frame(game, nullptr) : frame(ours, &ours, said);
                        e.there = memcmp(&out, &own, sizeof(Pose)) == 0;
                        const float dt = 1 / 60.f;
                        const Vec go_ = between(was.at, out.at) * (1 / dt), turn = turning(was, out, dt);
                        const Vec camGo = between(camWas.at, cam.at) * (1 / dt), camTurn = turning(camWas, cam, dt);
                        if (i > -38) {  // (over what the camera does of itself, where it is the same one still)
                            const bool other = i == 0 || i == 1;
                            e.jolt = std::max(e.jolt, airfx::length(go_ - going) - (other ? 0 : airfx::length(camGo - camGoing)));
                            e.twist = std::max(e.twist, (airfx::length(turn - turning_) - (other ? 0 : airfx::length(camTurn - camTurning))) * 57.3f);
                            if (i > 1) e.most = std::max(e.most, airfx::length(camGo)), e.lag = std::max(e.lag, airfx::length(between(cam.at, out.at)));
                        }
                        was = out, camWas = cam, going = go_, turning_ = turn, camGoing = camGo, camTurning = camTurn;
                    }
                    e.glides = int(g_glideBegun.load() - begun);
                    g_testNow += 3000, ms += 3000;
                    scriptTick(g_testNow);
                    return e;
                };
                g_logged.clear();
                const Even ski = looks(5.5, 3, 0, true), boat = looks(12, 3, 0, true);
                printf("     he looks round with the stick 0.3 s after it came: behind a jet ski the camera goes %.0f m/s, behind a "
                       "long boat %.0f; what the glide adds changes by %.2f and %.2f m/s a frame at the most, and turns by %.1f and %.1f degrees a second\n",
                       ski.most, boat.most, ski.jolt, boat.jolt, ski.twist, boat.twist);
                CHECK(ski.glides == 1 && boat.glides == 1 && ski.most > 15 && boat.most > 30,
                      "a fast look while changes of view are glided over: the drift camera is the same one on every frame, and no change");
                CHECK(ski.jolt < 0.7f && boat.jolt < 0.7f && ski.twist < 12 && boat.twist < 12 && ski.there && boat.there && ski.lag < 1.2f && boat.lag < 1.2f,
                      "so the picture goes round with it: never held, never let go of (%.2f m behind it at the most, what is left of the way in)", std::max(ski.lag, boat.lag));
                CHECK(!has(g_logged, "wasn't even"), "and the log has nothing to say against it");
                const Even on = looks(5.5, 0, 2.5, true), rests = looks(5.5, 0, 2.5, false);
                printf("     he turns the view at 143 degrees a second as it comes: the picture's turning changes by %.1f degrees a second "
                       "from one frame to the next at the most, its going by %.2f m/s; %.1f and %.2f where the drift camera comes in at rest\n",
                       on.twist, on.jolt, rests.twist, rests.jolt);
                CHECK(on.twist < 12 && on.jolt < 1 && on.there, "he turns the view as it comes: the picture goes on turning, with no stop in it");
                CHECK(rests.twist < 25 && rests.jolt < 3 && rests.there, "also where the drift camera doesn't take the turning over: then the picture slows down softly");
            }

            // (4d) The game's camera hops while a glide is under way and nobody asked for it: the log has the frames.
            {
                g_logged.clear();
                for (int i = 0; i < 40; i++) frame(walks(0), nullptr);
                viceGlideAllow(VICE_GLIDE_EVEN, 40);
                View v = vehicle;
                for (int i = 0; i < 90; i++) {
                    if (i == 12) v.x += 0.7;
                    frame(v, nullptr);
                }
                g_testNow += 100, scriptTick(g_testNow);
                float all = 0, added = 9, hop = 0;  // (the hop is 0.7 m in a frame of 16 ms: 42 m/s, the camera's own doing)
                if (const char* at = strstr(g_logged.c_str(), "its going changed by ")) sscanf(at, "its going changed by %f m/s at the most (by %f", &all, &added);
                if (const char* at = strstr(g_logged.c_str(), " | ")) sscanf(at, " | %f/", &hop);
                CHECK(has(g_logged, "a change of view wasn't even: the picture was") && std::fabs(all - 42) < 2 && added < 3 && std::fabs(hop - 0.8f) < 0.05f &&
                          has(g_logged, "frames -8 to 15: how the picture went") && !has(g_logged, "came in whole"),
                      "a hop of the game's own camera in the middle of a glide: the log has it, frame by frame (%.3f m), and whose doing it was (%.1f m/s, %.1f of it the glide's)", hop, all, added);
                g_logged.clear();
                g_testNow += 61000, ms += 61000;
                for (int i = 0; i < 40; i++) frame(walks(0), nullptr);
                viceGlideAllow(VICE_GLIDE_EVEN, 400);
                for (int i = 0; i < 90; i++) frame(vehicle, nullptr);
                g_testNow += 100, scriptTick(g_testNow);
                CHECK(has(g_logged, "changes of view glided over") && has(g_logged, "the picture's going changed by 1.9 m/s at the most over what the camera did itself") &&
                          !has(g_logged, "wasn't even"),
                      "and once a minute how evenly it went");
            }

            // (4e) The drift camera came a moment ago and first person is picked: it is let go of on the very frame the
            // picture sets off for his eyes. The picture does set off, and the game isn't asked before its time.
            {
                Pose car{};
                Craft::axes(car, 1.5708f, 0, 0), car.at = Craft::pack(300, 80, 30);
                memcpy(g_vehicle + kBody, &car, sizeof(car));
                g_headAt[0] = 299.6f, g_headAt[1] = 79.7f, g_headAt[2] = 30.6f, g_headThere = true;
                const Vec eyes{299.6f, 79.7f, 30.6f + kEyesUp};
                for (int i = 0; i < 40; i++) frame(walks(0), nullptr);
                Said said = in;
                said.arrives = true;
                View ours = drift(0);
                frame(ours, &ours, said);
                for (int i = 1; i < 50; i++) ours = drift(i / 60.0), frame(ours, &ours);
                const ULONGLONG since = g_testNow;
                const bool sets = viceGlideLead(g_vehicle);
                Pose was;
                memcpy(&was, g_frame, sizeof(was));
                const float from = airfx::length(world(was.at) - eyes);
                int asked = 0;
                float jolt = 0;
                Vec going{};
                View let = ours;  // (let go of, it eases over to the game's own, which is further back)
                for (int i = 0; i < 40 && !viceGlideAsks(since); i++, asked++) {
                    let.y -= 0.01 * i;
                    const Pose out = frame(let, nullptr);
                    const Vec now = between(was.at, out.at);
                    if (i) jolt = std::max(jolt, airfx::length(now - going));
                    was = out, going = now;
                }
                const float left = airfx::length(world(was.at) - eyes);
                CHECK(sets && asked >= 8 && asked <= 24 && left < 0.5f * from && jolt < 0.12f,
                      "first person picked a second after the drift camera came: the picture sets off, %.1f m of %.1f to go as the "
                      "game is asked %d frames on, and its step never changes by more than %.3f m", left, from, asked, jolt);
                viceGlideLeadOff();
                for (int i = 0; i < 90; i++) frame(walks(0), nullptr);
            }

            // (5) what isn't touched
            {
                // a scene: the frame handed on isn't the gameplay director's
                const View ours = drift(9), scene{320, 90, 40, 1, 0, 40};
                Said said;
                said.arrives = true;
                for (int i = 0; i < 30; i++) frame(walks(0), nullptr);
                const uint32_t shows = g_shows.load();
                Pose out = frame(scene, &ours, said, &ours);
                const Pose sceneP = pose(scene);
                for (int i = 0; i < 20; i++) out = frame(scene, &ours, Said(), &ours);
                CHECK(g_shows.load() == shows && memcmp(&out, &sceneP, sizeof(Pose)) == 0, "a scene shows while the drift camera comes: its frames are left alone");
                // a frame the drift camera didn't place (its word is a frame old)
                for (int i = 0; i < 30; i++) frame(walks(0), nullptr);
                frame(walks(0), &ours, said);
                const uint32_t before = g_shows.load();
                out = frame(walks(0), nullptr);
                CHECK(g_shows.load() == before, "the drift camera didn't place this frame: nothing is put in its place");
            }
            // (6) the drift camera lets go while the frame is put right (he is out again at once): back to the game's, glided over
            {
                for (int i = 0; i < 60; i++) frame(walks(0), nullptr);
                Said said;
                said.arrives = true;
                View ours = drift(0);
                frame(walks(0), &ours, said);
                for (int i = 1; i < 20; i++) ours = drift(i / 60.0), frame(walks(0), &ours);
                const uint32_t begun = g_glideBegun.load();
                Pose was;
                memcpy(&was, g_frame, sizeof(was));
                float worst = 0;
                bool home = false;
                for (int i = 0; i < 200; i++) {
                    const Pose out = frame(walks(0), nullptr);
                    worst = std::max(worst, airfx::length(between(was.at, out.at)));
                    was = out;
                    const Pose own = pose(walks(0));
                    home = memcmp(&out, &own, sizeof(Pose)) == 0;
                }
                CHECK(g_glideBegun.load() == begun + 1 && worst < 0.16f && home,
                      "the drift camera lets go a third of a second after it came: back to the game's picture in a glide (%.3f m a frame at the most)", worst);
            }
            // (7) what a frame costs while the finished frame is looked at
            {
                const View ours = drift(9);
                Said said;
                said.arrives = true;
                for (int i = 0; i < 30; i++) frame(walks(0), nullptr);
                frame(ours, &ours, said);
                Regs r{};
                r.rcx = reinterpret_cast<uint64_t>(g_frame);
                const Pose g = pose(ours);
                ViceChaseFrame c{};
                memcpy(c.pose, &g, sizeof(g));
                c.lens = 62, c.whole = true;
                const int kN = 20000;
                double best = 1e9;
                for (int n = 0; n < 5; n++) {
                    const int64_t t0 = perfNow();
                    for (int i = 0; i < kN; i++) {
                        put(kGameMs, ms += 16), c.ms = ms, viceChaseFrame(c);
                        memcpy(g_frame, &g, sizeof(Pose)), memcpy(g_frame + kLens, &ours.lens, 4);
                        g_glider.showSince = ms;  // (looked at all the while)
                        go(&r, g_image + kManagerCall);
                    }
                    best = std::min(best, double(perfNow() - t0) / 10 / kN);
                }
                printf("     a frame while the finished frame is looked at after the drift camera came: %.3f us (this machine, Linux)\n", best);
                CHECK(best < 1.5, "under a microsecond and a half");
                for (int i = 0; i < 200; i++) frame(ours, &ours);
                g_testNow += 100, scriptTick(g_testNow);
            }
        }
        viceGlideSet(0);
        CHECK(has(g_logged, "the glide between views is off"), "switched off again: said in the log");
        s.x += 3, viceGlideAllow(VICE_GLIDE_EVEN, 400), s.frame();
        CHECK(s.untouched(), "and a change of view is a cut again");
    }

    // ---- a reload
    g_testSlept = 0;
    onUnload();
    CHECK(callIsTheGames() && !g_craft.load() && g_testSlept >= 30, "unloaded: the call as it was, a moment waited");
    Regs r{};
    r.rcx = reinterpret_cast<uint64_t>(g_frame);
    const auto passes = [&](uint8_t* thunk) {  // the call led to THUNK by hand
        callFrom(g_image + kManagerCall, thunk);
        g_seen = Regs{}, r.rdx++;
        go(&r, g_image + kManagerCall);
        memcpy(g_image + kManagerCall, g_callThere, 8);
        return g_seen.rcx == r.rcx && g_seen.rdx == r.rdx;
    };
    static uint8_t spare[256];  // (an aircraft, were onFrame still called)
    g_craft.store(spare);
    const auto calls = [] {
        uint32_t n = 0;
        for (const auto& by : g_tally.by) n += by;
        return n;
    };
    const uint32_t before = calls();
    CHECK(passes(g_thunk) && calls() == before,
          "a thread on its way through still gets to the game's function, and never to the plugin");
    g_craft.store(nullptr);

    // ---- beside another camera mod
    CHECK(tryHook() == nullptr && has(g_logged, "another mod's hook"), "another camera mod's jump on the hand-off: ours goes before it");
    g_seen = Regs{}, go(&r, g_image + kManagerCall);
    CHECK(g_seen.rcx == r.rcx, "and its hook gets the frame");
    onUnload();
    CHECK(callIsTheGames(), "out again");

    // the same call led through another mod, outside the game's image
    auto* mod = pagesNear(g_image + kManagerCall);
    DWORD was;
    longJump(mod, reinterpret_cast<const void*>(&seenByGame));
    VirtualProtect(mod, 4096, PAGE_EXECUTE_READ, &was);
    callFrom(g_image + kManagerCall, mod);
    uint8_t theirs[8];
    memcpy(theirs, g_image + kManagerCall, 8);
    CHECK(tryHook() == nullptr, "another mod has the manager's call: ours goes before it");
    g_seen = Regs{}, go(&r, g_image + kManagerCall);
    CHECK(g_seen.rcx == r.rcx && g_seen.back == reinterpret_cast<uint64_t>(g_image + kManagerCall + 5), "and passes the frame on to it");
    onUnload();
    CHECK(memcmp(g_image + kManagerCall, theirs, 8) == 0, "unloaded: the call is that mod's again");
    // and one that came after ours keeps it when we go
    memcpy(g_image + kManagerCall, g_callThere, 8);
    CHECK(tryHook() == nullptr, "in once more");
    memcpy(g_image + kManagerCall, theirs, 8);
    onUnload();
    CHECK(memcmp(g_image + kManagerCall, theirs, 8) == 0 && has(g_logged, "another mod has the camera manager's call now"),
          "another mod took the call after us: unloading leaves it alone");
    CHECK(passes(g_thunk), "and its way through the old thunk still ends at the game's function");

    printf("%s: %d passed, %d failed\n", g_failed ? "FAIL" : "PASS", g_passed, g_failed);
    return g_failed ? 1 : 0;
}
