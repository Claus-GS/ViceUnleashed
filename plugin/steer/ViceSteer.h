// The steering wheel's way in and out, for the DLL it is in: ViceSteering.asi's own (dll.cpp), or ViceUnleashed's with
// ViceSteer.cpp among its files. Everything else in ViceSteer.cpp is out of sight of the other files.
#pragma once

#include <windows.h>

// As the DLL is loaded. False when ViceHook isn't there or is too old (its log says so): then nothing was started.
bool viceSteerAttach(HMODULE module);
// As the DLL is unloaded while the game goes on. Not as the game closes: its threads are gone by then.
void viceSteerDetach();
