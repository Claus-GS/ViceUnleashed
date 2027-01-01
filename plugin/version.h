// The plugin's version, set by scripts/build.sh from mod/manifest.ini (keep the two the same by hand otherwise).
#pragma once
#define MG_VERSION_MAJOR 1
#define MG_VERSION_MINOR 7
#define MG_VERSION_PATCH 0
#define MG_STR2(x) #x
#define MG_STR(x) MG_STR2(x)
#define MG_VERSION_STR MG_STR(MG_VERSION_MAJOR) "." MG_STR(MG_VERSION_MINOR) "." MG_STR(MG_VERSION_PATCH)
