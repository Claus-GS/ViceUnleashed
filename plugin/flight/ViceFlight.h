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
// R3 goes down, or is let go of (any thread, on every change). KEPT: the game doesn't get it, the drift camera looks behind
// itself. Else the game does: it cuts to its own view behind there, and back; and in a view of the mod's, the one from
// INSIDE or an aircraft's, the picture turns round to that and back instead.
void viceGlideR3(bool down, bool kept, bool inside);
// How long half a turn takes then, seconds: behind, and ahead again (0: in proportion to viceGlideSet's).
void viceGlideFlips(float behind, float ahead);
// The drift camera as it comes in (ViceUnleashed.cpp, which places that camera inside the game's own follow camera;
// this file has the finished frame). It comes in whole, and says so here on every frame it places: that frame as it
// wrote it, for which of the game's frames, and whether the view changes to it on this very frame. The change is
// glided over on the finished frame, as getting out is; and for a moment after it the finished frame is looked at:
// where the game shows something else there than the drift camera wrote (it blends its own cameras as the player
// sits down), the drift camera's frame is put in its place, so that nothing of that shows through. The same for a
// moment after the game changes the follow camera it shows, whenever that is (WATCH): it may blend those too.
struct ViceChaseFrame {
    unsigned char pose[0x40];  // three axes and a place, as the game keeps them in a camera
    float lens;                // the field of view it wants, degrees; 0: the game's own
    unsigned ms;               // the game's time it was worked out for
    bool whole;                // the drift camera is all of the view (not on its way out, not standing aside)
    bool arrives;              // ... from this very frame on: the view changes here
    bool watch;                // the game changed the follow camera under it: the finished frame is looked at anew
    float times;               // that change is glided over in this many times the usual length
    float goes[3];             // how the vehicle goes, metres a second in the world's axes
    float off;                 // (for the log: degrees the game's own follow camera looked away from the picture)
};
// The game's camera thread, each time the drift camera has placed itself.
void viceChaseFrame(const ViceChaseFrame& f);
// For how long the finished frames have been looked at without a break, ms of the game's time; 0: they aren't now.
unsigned viceGlideSeen();
// Whether the finished frame is put right after the drift camera came in (true as built; for tuning).
void viceChaseShow(bool on);

// The way into first person: before the game is asked, the picture sets off for the player's eyes in VEHICLE (its
// CVehicle). viceGlideLead: true when it has (from now on viceGlideAsks(when that was, GetTickCount64) says when the
// game is to be asked), false when there is no way in: ask at once. viceGlideAsked: the game is asked now, and the way
// in ends MS from now if its change of view doesn't come. viceGlideLeadOff: first person isn't wanted after all.
bool viceGlideLead(void* vehicle);
bool viceGlideAsks(unsigned long long since);
void viceGlideAsked(unsigned ms);
void viceGlideLeadOff();
