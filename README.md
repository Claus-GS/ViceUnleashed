# ViceUnleashed

**Manual gears** and an **ignition key** for cars, **balance wheelies** and a **kickstart** for bikes, **rally
stages** with pace notes, and a **better camera for helicopters and planes**, all in one mod for GTA VI story mode on PC, as a
[ViceHook](https://github.com/0x000NULL/vicehook) mod.

> [!IMPORTANT]
> **Already using my older mods? Take Vice Shift, Vice Wheelie, Vice Rally and Vice Flight out before you install this
> one.** All four are built in here, so you don't need them any more, and an old copy left in keeps ViceUnleashed or its
> air camera switched off. The steps are under [Take my old mods out first](#take-my-old-mods-out-first).
>
> **PlayStation controller under VODKA? SDL3 is required.** How to set it up is under [Requirements](#requirements).

<p align="center"><img src="docs/media/drift.webp" width="800" alt="Gameplay: a long drift down a country road, the camera swinging out with the car, the gear panel and a climbing drift score in the corner"></p>
<p align="center"><em><b>Cars.</b> Manual gears and one long drift, with a camera that swings out with the slide and a score that climbs past 4,000.</em></p>

<p align="center">
<img src="docs/media/bike.webp" width="49%" alt="Gameplay: Lucia kicks a dirt bike over, rides off and holds a wheelie, with the balance dial beside the rider">
<img src="docs/media/rally.webp" width="49%" alt="Gameplay: the start lights of a rally stage go from red to green and the car sets off, with the stage clock and pace notes on the screen">
</p>
<p align="center"><em><b>Bikes.</b> Kick it over, pull the front wheel up and balance it yourself. &nbsp; <b>Rally.</b> Five red lights, then flat out by the pace notes.</em></p>

<p align="center">
<img src="docs/media/plane.webp" width="49%" alt="Gameplay: a yellow biplane flies a loop and the camera goes over the top with it">
<img src="docs/media/helicopter.webp" width="49%" alt="Gameplay: a Sea Sparrow helicopter climbs from the water and over a bridge, with the skyline ahead">
</p>
<p align="center"><em><b>Planes.</b> A full loop, and the camera goes over the top with you. &nbsp; <b>Helicopters.</b> Lower on the screen, so you see where you are flying.</em></p>

It joins [Vice Shift](https://github.com/Claus-GS/ViceShift), [Vice Wheelie](https://github.com/Claus-GS/ViceWheelie),
Vice Rally and Vice Flight on one base. The mod sees what you get into and gives you only the controls for that.

## Why four mods became one

I made these as separate mods first. Each was fun alone, but together they meant four menus, four sets of buttons and
parts that didn't know about each other. So I rebuilt them on one base.

- **Fewer buttons to remember.** Four menus on four shortcuts became one menu, on R1 + D-pad up or F12. One shortcut goes
  through all the car cameras.
- **One answer to what you're driving.** Before, each mod decided for itself, so a bike could ask for the car key and the
  kickstart at once. Now a car gets the key, a bike gets the kick and an aircraft gets the air camera.
- **Rally works with everything else.** The start lights wait until your engine runs. With the separate mods the clock
  could start with the engine off.
- **No accidents in a stage.** Going back to your spawn point used to end the run with one wrong press. It is locked from
  the start line to the finish, and the menu shows only what you need there.
- **One install, one update**, and one place for your settings.
- **If one part has a problem, the rest keeps going.**

## What's in it

**In a car**

- **A manual gearbox.** Circle shifts up, Square shifts down, and L1 can be a clutch. Each gear has a real rev limiter.
- **Turn the key.** The left stick round half a circle starts the engine, and you hear the starter.
- **Drift mode or race mode**, launch control, left-foot braking, rev-matched downshifts, stalls and a drift score.
- **A drift camera** that swings out with the slide, and **an in-car view** where your head leans and looks into it.
- **A spawn point** you set yourself and go back to.

**On a bike**

- **Balance wheelies and stoppies.** A dial shows a needle and a green spot; the throttle, the brake and the stick keep
  the one on the other.
- **A kickstart.** Hold the throttle, take the left stick up and flick it down.
- **A bunny hop** on a flick of the stick, and manual gears on motorbikes and quads.

**Rally, with either**

- **Eight stages** on the tracks of the game's own Animal Crackers off-road races, both ways, against rival times.
- **A championship** of four rallies, **time attack** against your own best, and **stages you record yourself**.
- **Pace notes** on the screen, and in a co-driver's voice you can make on your own PC.

**In the air**

- **A better camera** behind every helicopter and plane: the aircraft lower on the screen, a view of the ground as you
  land, more speed when you are fast, and a level horizon.
- **Four presets**, Close, Normal, Far and Cinematic, and settings of their own for helicopters and for planes.

Controller or keyboard. What you change in the menu is kept.

## Versions

| Version | Date | What's new |
|---|---|---|
| 1.0.1 | 25 December 2026 | The first release: the R1 buttons no longer come with the middle finger |
| 1.0.0 | 25 December 2026 | The aircraft flight recorder is out |
| 0.6.2 | 25 December 2026 | Less work for the gear panel, the drift camera and the key checks; nothing looks or plays differently |
| 0.6.1 | 25 December 2026 | The camera goes round a loop with the plane, with no more flips |
| 0.6.0 | 25 December 2026 | Vice Flight is built in: the camera for helicopters and planes, on a new Aircraft page |
| 0.5.1 | 24 December 2026 | R1 and D-pad up pressed together open the menu too, not the phone |
| 0.5.0 | 24 December 2026 | The new sunset menu, on R1 + D-pad up; the phone from every camera; R1 + R3 goes through all the cameras |
| 0.4.2 | 24 December 2026 | The first version here: Vice Shift, Vice Wheelie 1.5.2 and Vice Rally 0.6.1 as one mod |

The full history is in [CHANGELOG.md](CHANGELOG.md).

## Help wanted: test it, improve it

ViceUnleashed is new. It passes its offline tests and has had its first drives in the game, and it needs many more, in
more cars, on more bikes and on more setups. **Testers and contributors are very welcome.**

- **Test it** and say what feels wrong or breaks: [open an issue](../../issues/new/choose) with the car or bike, your
  runner and pad, and the `ViceUnleashed` lines from `ViceHook.log`. A short clip says the most.
- **Improve it**: pull requests of any size are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) says how to build it and run
  the tests without the game.

## Requirements

- GTA VI (PC build 1.0.2.1) under a runner that ViceHook supports: VODKA, larp, VIctory or darner.
- [ViceHook](https://github.com/0x000NULL/vicehook/releases) **0.24.0 or newer**, with `ViceLua.asi` (installed by
  ViceHook's `install.bat`) or ViceMenu.
- A controller or a keyboard.
- **SDL3, if you play with a PlayStation controller under VODKA. This is required.**
  1. In VODKA's launcher, install **SDL3** under *System > Runtimes*.
  2. Set *Controls > Controller > PlayStation controller input* to **SDL**.
  3. Start the game again.

  Without it the mod can't keep your shift buttons from the game, and every shift with Circle or Square also does what
  that button normally does.

## Install

Close the game first.

### Take my old mods out first

Skip this if you never had Vice Shift, Vice Wheelie, Vice Rally or Vice Flight.

1. If you recorded your own rally stages, copy the `stage-custom-*` files out of `mods\scripts\vice-rally` and keep them
   somewhere safe.
2. Take out the ones you have, from a command prompt in ViceHook's folder:

   ```
   install.bat -RemoveMod vice-shift
   install.bat -RemoveMod vice-wheelie
   install.bat -RemoveMod vice-rally
   install.bat -RemoveMod vice-flight
   ```

   Or by hand: delete `ViceShift.asi`, `ViceWheelie.asi` and `ViceFlight.asi` from the mods folder, and `vice-shift`,
   `vice-wheelie`, `vice-rally` and `vice-flight` from its `scripts` folder.
3. After you install ViceUnleashed, put your saved stage files in `mods\scripts\viceunleashed`.

With Vice Shift or Vice Wheelie still there, ViceUnleashed does nothing and tells you which to take out. With Vice Flight
still there, only the air camera in here rests. Settings, best times and points from the old mods aren't carried over.

### Install ViceUnleashed

**With ViceHook's installer** (recommended): get `ViceUnleashed-<version>.zip` from [Releases](../../releases), or build it
(see below), then:

```
install.bat -Mod path\to\ViceUnleashed-1.0.1.zip
```

`install.bat -RemoveMod viceunleashed` takes it out again. An update keeps what you set in the menu; `config.lua` is
replaced, so copy any edits you made to it first.

**By hand:** open the zip and copy

- `asi\ViceUnleashed.asi` into the mods folder, the one with `ViceHook.dll` in it (for VODKA, `mods` next to
  `vodka.exe`);
- the `scripts\viceunleashed` folder into that mods folder's `scripts` folder, so you end up with
  `mods\scripts\viceunleashed\main.lua`.

Start the game. `ViceHook.log` in the mods folder should soon have a line that says `ViceUnleashed.asi: 1.0.1 loaded` and
one that says `ViceUnleashed 1.0.1 loaded`.

## What starts how

| You get in or on | Engine | Gears | Wheelies, hop | Drift camera, in-car view |
|---|---|---|---|---|
| A car | **Turn the key**: left stick round half a circle | manual | never | yes |
| A motorbike or a quad | **Kick it**: hold the throttle, left stick up, then flick it down | manual | yes | no |
| A bicycle | none | none | yes | no |
| An electric car | the game's | none | never | yes |
| Something with no doors that could be a buggy or a bike | the game starts it | manual | not until it leans like a bike | yes |
| A helicopter or a plane | the game's | none | never | the air camera |
| Boats, trains | the game's | none | never | no |

The mod works out what you are on once, as you get in, and every part goes by that one answer. The top line of the
menu says what it was taken for. If it is ever wrong, put the name from `ViceHook.log` under `car_models` or
`bike_models` in `config.lua`.

## Controls

| Pad | Keyboard | |
|---|---|---|
| R1 + D-pad up, held half a second | F12 | The menu |
| Circle / Square | Page Up / Page Down | Shift up / down |
| **In a car:** left stick round half a circle | `key_ignition` | Turn the key |
| L1, held (when it is on) | `key_clutch` | Clutch |
| Standing, pedals out: left stick round a full circle | `key_ignition` | Switch the engine off |
| R1 held, then R3 | `key_view` | Next camera: the game's own, drift, driver's seat, hood, bumper |
| R3, right stick | | Look behind, look to a side (drift camera) |
| L1 + D-pad down / up, held | | Set a spawn point / go back to it |
| **On a bike:** throttle held, left stick up, then flicked down | throttle held, T, then Z | Kick it over |
| Before the kick: brake, held | brake, held | Walk the bike backwards |
| Throttle + left stick back | throttle + Z | Wheelie |
| Brake + left stick forward | brake + T | Stoppie |
| Left stick flicked from bottom to top | B | Bunny hop |
| **In both:** R1 held, then L1 | `key_toggle` | Automatic or manual |
| **In a stage:** R1 + L3, held half a second | the menu | Back on the road (+10 s); in time attack, start again; in a recording, save it |

The keys in `this type` have none until you give them one. Buttons and keys are changed in the menu, under
**Options > Buttons**, or in `config.lua`.

If another of your mods opens on R1 + D-pad up as well, pick another pair for this menu there. The separate Vice Rally
does, and it has to be taken out anyway.

## The menu

<p align="center"><img src="docs/media/menu.webp" width="800" alt="Gameplay: going through the sunset menu, from the Bikes page to the Rally page and a stage's start page with its map"></p>
<p align="center"><em>One menu for everything: here from Bikes to a rally stage and its map.</em></p>

<p align="center"><img src="docs/media/menu.png" width="860" alt="The menu: a sunset with palms over the rows Cars, Bikes, Rally, Aircraft, Camera, Screen and Options; beside it the Bikes page, and the small orange menu of a running stage"></p>
<p align="center"><em>The first page, the Bikes page, and the one short page there is while a stage runs.</em></p>

Up and down pick a row, left and right change it, Cross opens a page, Circle goes back to the row you came from. A
line at the foot says what each row does. Press the two together or R1 first: the game gets no D-pad up then, so the
phone stays shut.

With no weapon out, R1 at the wheel is the middle finger. As part of one of the mod's pairs the game doesn't get it. By
itself it still does it: a tap as you let go, or held for 0.7 s.

- **Cars**: the key, gears, race mode, brakes and drifting.
- **Bikes**: the kickstart, gears, wheelies, the hop.
- **Rally**: stages, the championship, time attack, your own stages, and their settings.
- **Aircraft**: the camera for helicopters and planes. Four presets, and settings of their own for each of the two.
- **Camera**: the game's own, the drift camera or the in-car view. One at a time. While your phone is out, the game's
  own camera shows.
- **Screen**: what is shown, km/h or mph, and how strong the pad buzzes.
- **Options**: the whole mod on or off, your own buttons and keys, and a reset that asks once more first.

`scripts\viceunleashed\config.lua` has the starting values and the few things the menu doesn't: gears per model and the
vehicle lists.

## Rally

**Rally**, then how you want to drive, then what, then **Start**. The menu puts you on the start line.

- **Stage**: one run against eleven rival times.
- **Championship**: the season (four rallies, with points) or one rally. You drive to each start, marked on the map.
- **Time attack**: you against your own best.
- **Record your own stage**: stop on the start line, pick a slot, drive the road once, then R1 + L3.

The eight stages are the tracks of the game's own Animal Crackers off-road races, and run both ways. You can drive them
with a car or a bike.

1. Start the engine: turn the key, or kick the bike over. The start lights wait for it.
2. Moving before **GO** costs 10 seconds.
3. The clock is at the top left, the corners ahead at the top centre, the next two checkpoints on the minimap.

**While a stage runs, only the driving works.** That is shifting, the clutch, the handbrake and starting the engine, and
on a bike the wheelies and the hop. The spawn point, the quick buttons and switching the engine off by hand do nothing
until the stage is over. The menu button opens one short page: back on the road, start again, leave or retire. Driving
to a start of the championship is not part of the stage, so everything works on the way.

**The co-driver's voice** has to be made once, from a voice Windows has: right-click `make-voice.ps1` in
`scripts\viceunleashed` and choose **Run with PowerShell**. Without it the notes are only shown.

**Weather** is picked under **Start**, and what was there before comes back after the stage.

A stage's pace notes, splits and width can be changed in its file. How is in [docs/RALLY.md](docs/RALLY.md).

## How it works

One Lua mod with a small native plugin. The Lua side works out what you are on, and hands each part only what is its own.
The plugin, `ViceUnleashed.asi`, does what a script can't: it sets the gear's speed cap in the car's own physics, keeps
the mod's buttons from the game, and places the drift camera and the in-car view on every frame the game draws.

[docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md) says how the parts are kept out of each other's way.

## Known limits

- **Story mode only.**
- **The engine sound is still the game's**, and so are its own gear changes underneath. The engine note doesn't follow
  your gear.
- **The drift camera and the in-car view are for cars**, and work in game build 1.0.2.1 only. The drift camera doesn't
  avoid walls, and you can't aim from the car while it is on.
- **The kickstart asks every time you get on**, also on a bike you left running a moment ago.
- **Don't run it beside** Vice Shift, Vice Wheelie, Vice Rally or Vice Flight.
- **The air camera** works in game build 1.0.2.1 only.

## If something's off

| You see | It means |
|---|---|
| Shifting also does something else in the game | The pad isn't read through SDL3: see Requirements. |
| *ViceUnleashed.asi missing: no limiter, no cameras* | `ViceUnleashed.asi` isn't next to `ViceHook.dll`, or the game wasn't restarted since it was copied in. |
| *ViceUnleashed.asi is old: update it* | Copy in the plugin from the same zip as the scripts. |
| *Off: take ... out, it is built in* | One of the separate mods is still installed. Take it out (see Install). |
| The bike won't start, the screen says KICK | That is the kickstart: hold the throttle, left stick to the top, flick it to the bottom. |
| The car won't start, the screen says ENGINE OFF | Turn the key: the left stick round half a circle. |
| A car is taken for a bike, or the other way round | Put its name from `ViceHook.log` under `car_models` or `bike_models` in `config.lua`. |
| One part stopped | `ViceHook.log` has the error; the other parts go on. Save `config.lua` to start it again. |
| F12 does nothing | Another window has the keyboard: click into the game. |

When reporting a problem, please include the `ViceUnleashed` and `ViceUnleashed.asi` lines from `ViceHook.log`, your
ViceHook version, your runner, and the car or bike.

## Building from source

On Linux, WSL or MSYS2, with Lua 5.4, luacheck, g++, MinGW-w64 and zip:

```
scripts/build.sh
```

It checks the versions agree, lints, runs the offline tests (`lua5.4 tools/test.lua`, no game needed) and the plugin's
hook test, builds `ViceUnleashed.asi`, and writes `dist/ViceUnleashed-<version>.zip`. GitHub Actions runs the same on
every push and pull request; its Release workflow (run from the Actions tab, or for a pushed `v*` tag) publishes the zip.
[CONTRIBUTING.md](CONTRIBUTING.md) has more.

## Credits

Made by Claus. Built on [ViceHook](https://github.com/0x000NULL/vicehook) by Ethan Aldrich. Where the game finishes its
cameras was found in [FirstPersonRealism](https://github.com/watafoki/FirstPersonRealism) by watafoki and
[fp-drivecam](https://github.com/reqlay/fp-drivecam) by reqlay (both MIT). The in-car view's head movement follows Assetto
Corsa's NeckFX; the code is our own.

## Licence

MIT, see [LICENSE](LICENSE). Third-party material in the repository is listed in [NOTICE.md](NOTICE.md).

ViceUnleashed is a fan-made mod, not made by, endorsed by or affiliated with Rockstar Games or Take-Two Interactive.
