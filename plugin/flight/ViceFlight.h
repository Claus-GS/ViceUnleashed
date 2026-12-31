// The air camera's way in and out, for the DLL it is in: ViceFlight.asi's own (dll.cpp), or a bigger mod's plugin with
// ViceFlight.cpp among its files. Everything else in ViceFlight.cpp is out of sight of the other files.
#pragma once

#include <windows.h>

// As the DLL is loaded. False when ViceHook isn't there or is too old (its log says so): then nothing was started.
bool viceFlightAttach(HMODULE module);
// As the DLL is unloaded while the game goes on. Not as the game closes: its threads are gone by then.
void viceFlightDetach();

// The air camera keeps out of the world (roomfx.h): wanted or not, and the numbers the mod says for it, if any (for
// tuning while the game runs). Any script thread.
namespace roomfx {
struct Said;
}
void viceRoomSet(bool on, const roomfx::Said& said);

// ---- the glide between views (glidefx.h), on the frame this file has its hand on. For the DLL's other scripts: any
// script thread. A change of view that the mod makes itself is glided over when the script that makes it says so.
enum { VICE_GLIDE_EVEN = 1, VICE_GLIDE_ARRIVE = 2, VICE_GLIDE_LEAVE = 3 };  // (glidefx::Shape)
// How long a glide takes, seconds; 0: none, and the frames aren't looked at.
void viceGlideSet(float seconds);
// The player drives: the frames are looked at for MS from now. Said on every tick while he does.
void viceGlideLive(unsigned ms);
// The mod changes the view within MS from now: that cut is glided over, in SHAPE.
void viceGlideAllow(int shape, unsigned ms);
// The way into first person: before the game is asked, the picture sets off for the player's eyes in VEHICLE (its
// CVehicle). viceGlideLead: true when it has (from now on viceGlideAsks(when that was, GetTickCount64) says when the
// game is to be asked), false when there is no way in: ask at once. viceGlideAsked: the game is asked now, and the way
// in ends MS from now if its change of view doesn't come. viceGlideLeadOff: first person isn't wanted after all.
bool viceGlideLead(void* vehicle);
bool viceGlideAsks(unsigned long long since);
void viceGlideAsked(unsigned ms);
void viceGlideLeadOff();
