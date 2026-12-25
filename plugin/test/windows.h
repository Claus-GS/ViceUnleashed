// A stand-in for <windows.h> with just what ViceUnleashed.cpp uses, over POSIX, so its hook code can be tested on
// Linux (plugin/test/hook_test.cpp). Memory calls map to mmap; the rest is enough for the tests.
#pragma once
#include <stdint.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include <wchar.h>

typedef int BOOL;
typedef unsigned long DWORD;
typedef long LONG;
typedef long long LONG64;
typedef unsigned long long ULONGLONG;
typedef void* LPVOID;
typedef void* PVOID;
typedef void* HANDLE;
typedef void* HMODULE;
typedef struct { DWORD dwAllocationGranularity; } SYSTEM_INFO;
// (two words the real header makes macros of, from 16-bit days: a field or a variable can't be named so)
#define far
#define near
#define TRUE 1
#define FALSE 0
#define APIENTRY
#define WINAPI
#define MEM_RESERVE 0x2000
#define MEM_COMMIT 0x1000
#define MEM_RELEASE 0x8000
#define PAGE_NOACCESS 0x01
#define PAGE_READONLY 0x02
#define PAGE_READWRITE 0x04
#define PAGE_WRITECOPY 0x08
#define PAGE_EXECUTE_READ 0x20
#define PAGE_EXECUTE_READWRITE 0x40
#define PAGE_EXECUTE_WRITECOPY 0x80
#define PAGE_GUARD 0x100
// <psapi.h>'s record of one page, as K32QueryWorkingSetEx fills it in
typedef struct {
    PVOID VirtualAddress;
    struct {
        uintptr_t Valid : 1, ShareCount : 3, Win32Protection : 11, Shared : 1, Node : 6, Locked : 1, LargePage : 1,
            Reserved : 7, Bad : 1, ReservedUlong : 32;
    } VirtualAttributes;
} PSAPI_WORKING_SET_EX_INFORMATION;
#define DLL_PROCESS_ATTACH 1
#define DLL_PROCESS_DETACH 0

// set by the test
extern HMODULE g_testSdl;            // what GetModuleHandleW(L"SDL3.dll") gives
extern void* g_testButtonFn;         // what GetProcAddress(sdl, "SDL_GetGamepadButton") gives
extern const wchar_t* g_testPlugin;    // another plugin that is loaded, by name (or nullptr)
extern const void* g_testCode;         // an address in a module, and that module's path
extern const wchar_t* g_testCodeName;
extern ULONGLONG g_testNow;          // GetTickCount64

inline ULONGLONG GetTickCount64() { return g_testNow; }
inline void GetSystemInfo(SYSTEM_INFO* si) { si->dwAllocationGranularity = 65536; }
inline LPVOID VirtualAlloc(LPVOID at, size_t size, DWORD, DWORD) {
    void* p = mmap(at, size, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE,
                   -1, 0);
    return p == MAP_FAILED ? nullptr : p;
}
inline BOOL VirtualFree(LPVOID p, size_t, DWORD) { return munmap(p, 65536) == 0; }
inline BOOL VirtualProtect(LPVOID, size_t, DWORD, DWORD* was) { *was = PAGE_EXECUTE_READWRITE; return TRUE; }
inline void* GetCurrentProcess() { return nullptr; }
inline BOOL FlushInstructionCache(void*, const void*, size_t) { return TRUE; }
inline LONG64 InterlockedCompareExchange64(volatile LONG64* d, LONG64 x, LONG64 c) {
    return __sync_val_compare_and_swap(d, c, x);
}
inline HMODULE GetModuleHandleW(const wchar_t* name) {
    if (g_testPlugin && wcscmp(name, g_testPlugin) == 0) return reinterpret_cast<HMODULE>(0x77);
    return wcscmp(name, L"SDL3.dll") == 0 ? g_testSdl : nullptr;
}
#define GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS 4
#define GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT 2
inline BOOL GetModuleHandleExW(DWORD, const wchar_t* at, HMODULE* m) {
    *m = g_testCode && at == g_testCode ? reinterpret_cast<HMODULE>(0x78) : nullptr;
    return *m != nullptr;
}
inline DWORD GetModuleFileNameW(HMODULE, wchar_t* path, DWORD n) {
    wcsncpy(path, g_testCodeName, n);
    return static_cast<DWORD>(wcslen(g_testCodeName));
}
inline void* GetProcAddress(HMODULE m, const char* name) {
    return m == g_testSdl && strcmp(name, "SDL_GetGamepadButton") == 0 ? g_testButtonFn : nullptr;
}
inline BOOL DisableThreadLibraryCalls(HMODULE) { return TRUE; }
// (the plugin's own timers: 100 ns ticks, as on Windows)
typedef struct { LONG64 QuadPart; } LARGE_INTEGER;
inline BOOL QueryPerformanceCounter(LARGE_INTEGER* t) {
    timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    t->QuadPart = ts.tv_sec * 10000000LL + ts.tv_nsec / 100;
    return TRUE;
}
inline BOOL QueryPerformanceFrequency(LARGE_INTEGER* f) { return f->QuadPart = 10000000, TRUE; }
inline void Sleep(DWORD) {}
