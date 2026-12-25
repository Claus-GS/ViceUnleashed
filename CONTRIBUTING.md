# Contributing to ViceUnleashed

Test reports, ideas and pull requests are all welcome.

## Testing

Drive it, ride it, run a stage, and [open an issue](../../issues/new/choose) for anything that feels wrong or breaks.
Please include:

- the car or the bike (`ViceHook.log` names each one you get in or on);
- your runner (VODKA, larp, ...) and its version, your ViceHook version, and your pad;
- the `ViceUnleashed` and `ViceUnleashed.asi` lines from `ViceHook.log` in the mods folder;
- for a camera or a wheelie, a short clip; for a stage, its name and how far in it was.

"It feels twitchy at low speed in this car" is a useful report. Feel is the point.

## Changing the code

- `mod/main.lua` puts the parts together, and says at its top which file does what. `mod/core.lua` is what every part
  stands on, `mod/settings.lua` and `mod/config.lua` are the settings.
- `mod/gears.lua` is the cars' side and the gears, `mod/wheelie.lua` the bikes' side, `mod/rally*.lua` the stages,
  `mod/menu.lua` the one menu, `mod/panel.lua` how it looks and is worked.
- `plugin/ViceUnleashed.cpp` is the native plugin: the speed cap, the buttons kept from the game, the drift camera
  (`plugin/chasefx.h`) and the in-car view (`plugin/neckfx.h`).
- `tests/` runs the mod in ViceHook's stand-in game (`tools/fake-game.lua`), with a small car and a small bike in
  `tests/support/`. No game needed.
- [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md) says how the parts are kept out of each other's way. Read it first.

The rule of this mod is that no part gets in another's way. Something only a car needs never runs on a bike, and the
other way round; nothing but driving works in a running stage.

Build and test with `scripts/build.sh` (Lua 5.4, luacheck, g++, MinGW-w64, zip), or just the Lua tests with
`lua5.4 tools/test.lua`. GitHub Actions runs the same on every push and pull request. Add or change a test for what you
change, and say what you tried in the game if you could.

## Releases

The version is in `mod/manifest.ini`, `mod/settings.lua`, `plugin/version.h` and `CHANGELOG.md` (the build checks they
agree). A maintainer runs the **Release** workflow in the Actions tab (or pushes a `v<version>` tag): it builds, tests,
and publishes the zip with the notes from `CHANGELOG.md`.
