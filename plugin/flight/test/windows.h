// A stand-in for <windows.h> with just what ViceFlight.cpp uses, over POSIX, so its hook can be tested on Linux
// (plugin/test/hook_test.cpp). Memory calls map to mmap and mprotect; the clock is the test's.
#pragma once
#include <stdint.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>

typedef int BOOL;
typedef unsigned long DWORD;
typedef long long LONG64;
typedef unsigned long long ULONGLONG;
typedef void* LPVOID;
typedef void* PVOID;
typedef void* HANDLE;
typedef void* HMODULE;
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

extern ULONGLONG g_testNow;  // set by the test: GetTickCount64
extern int g_testSlept;      // and what Sleep was asked for, in all
extern bool g_testFull, g_testLocked;  // no memory to be had; no protection to be changed

inline ULONGLONG GetTickCount64() { return g_testNow; }
inline LPVOID VirtualAlloc(LPVOID at, size_t size, DWORD, DWORD) {  // (AT only if it is free, as on Windows)
    if (g_testFull) return nullptr;
    void* p = mmap(at, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | (at ? MAP_FIXED_NOREPLACE : 0), -1, 0);
    return p == MAP_FAILED ? nullptr : p;
}
inline BOOL VirtualFree(LPVOID, size_t, DWORD) { return TRUE; }
inline BOOL VirtualProtect(LPVOID p, size_t n, DWORD now, DWORD* was) {
    // (what was there is always said to have been read, write and run: the stand-in game image is)
    *was = PAGE_EXECUTE_READWRITE;
    const uintptr_t at = reinterpret_cast<uintptr_t>(p), page = at & ~uintptr_t(4095);
    return !g_testLocked && mprotect(reinterpret_cast<void*>(page), at + n - page,
                                     now == PAGE_EXECUTE_READ        ? PROT_READ | PROT_EXEC
                                     : now == PAGE_EXECUTE_READWRITE ? PROT_READ | PROT_WRITE | PROT_EXEC
                                                                     : PROT_READ | PROT_WRITE) == 0;
}
inline LONG64 InterlockedCompareExchange64(volatile LONG64* at, LONG64 want, LONG64 have) {
    return __sync_val_compare_and_swap(at, have, want);
}
inline void* GetCurrentProcess() { return nullptr; }
inline BOOL FlushInstructionCache(void*, const void*, size_t) { return TRUE; }
inline HMODULE GetModuleHandleW(const wchar_t*) { return nullptr; }
inline void* GetProcAddress(HMODULE, const char*) { return nullptr; }
inline BOOL DisableThreadLibraryCalls(HMODULE) { return TRUE; }
typedef struct { LONG64 QuadPart; } LARGE_INTEGER;  // (100 ns ticks, as on Windows)
inline BOOL QueryPerformanceCounter(LARGE_INTEGER* t) {
    timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    t->QuadPart = ts.tv_sec * 10000000LL + ts.tv_nsec / 100;
    return TRUE;
}
inline BOOL QueryPerformanceFrequency(LARGE_INTEGER* f) { return f->QuadPart = 10000000, TRUE; }
inline void Sleep(DWORD ms) { g_testSlept += int(ms); }
