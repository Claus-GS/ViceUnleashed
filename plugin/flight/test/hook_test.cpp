// Tests ViceFlight.cpp on Linux, on real machine code: a stand-in game image with the camera manager's call and the
// hand-off at the places they have in game build 1.0.2.1, an aircraft flown past it frame by frame, and stand-ins for ViceHook's natives, events and guarded read.
//   g++ -std=c++17 -I plugin/test plugin/test/hook_test.cpp -o build/hook_test && build/hook_test
#include <cstddef>
#include <cstdio>
#include <cwchar>
#include <string>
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
static void fakeInit(uint64_t id) { g_native = id; }
static void fakePush(uint64_t) {}
static uint64_t* fakeCall() {
    g_natives++;
    g_answer[0] = g_answer[1] = 0;
    if (g_native == 0x6471F11FF69D8A77ull) g_answer[0] = 7;
    if (g_native == 0xE5D157829F6B52FEull && g_flies) g_answer[0] = 77;
    if (g_native == 0x8F49AC9944BF22DDull) g_answer[0] = g_pilot ? 7 : 8;
    return g_answer;
}
static void* guidToVehicle(const Ent* e) { return e->a == 77 ? g_vehicle : nullptr; }
static void* viewState() { return g_view; }

// The hand-off: its own first bytes while the plugin looks at them, seenByGame from then on.
static void handOffLooks() { memcpy(g_image + kHandOff, kHandOffHead, sizeof(kHandOffHead)); }
static void handOffRuns() { longJump(g_image + kHandOff, reinterpret_cast<const void*>(&seenByGame)); }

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
