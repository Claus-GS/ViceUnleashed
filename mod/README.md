# ViceUnleashed

**One mod for cars, bikes, rally, aircraft and the airboat** in GTA VI story mode on PC: the manual gears, the ignition key, the drift
camera and the in-car view of Vice Shift, the wheelies, the bunny hop and the kickstart of Vice Wheelie, and the stages, the
championship and the pace notes of Vice Rally, and the air camera of Vice Flight. One menu, one plugin, and no part gets
in another's way.

This is version 1.7.0. It passes its offline tests, and its cameras, motorboats, airboat, automatic wheelies and helicopter
stunts have been driven in the game.

## What you need

- **GTA VI** build 1.0.2.1.
- **[ViceHook](https://github.com/0x000NULL/vicehook/releases)** 0.24.0 or newer.
- **SDL3, if you play with a PlayStation controller under VODKA. This is required.**
  1. In VODKA's launcher, install **SDL3** under *System > Runtimes*.
  2. Set *Controls > Controller > PlayStation controller input* to **SDL**.
  3. Start the game again.

  Without it the mod can't keep your shift buttons from the game: every shift with Circle or Square also does what
  that button normally does. If the mod notices this while you drive, it tells you on the screen.

  You can skip this if you play on a keyboard.

## What starts how

| You get in or on | Engine | Gears | Wheelies, hop | Drift camera, in-car view |
|---|---|---|---|---|
| A car or a side-by-side | **Turn the key**: left stick round half a circle | manual | never | yes |
| A motorbike, a scooter or a quad | **Kick it**: hold the throttle, left stick up, then flick it down | manual | yes | no |
| A bicycle | none | none | yes | no |
| An electric car | the game's | none | never | yes |
| Something with no doors that could be a buggy or a bike | the game starts it | manual | not until it leans like a bike | yes |
| A helicopter or a plane | the game's | none | never | the air camera |
| An airboat | the game's | none | never: 360s on water | no |
| A motorboat, once switched on | the game's | none | never | no |
| Other boats, trains | the game's | none | never | no |

The mod works out what you are on once, as you get in, and every part goes by that one answer. The top line of the
menu says what it was taken for. If it is ever wrong, put the name from `ViceHook.log` under `car_models` or
`bike_models` in `config.lua`.

## Install

Check **What you need** above, then close the game.

1. Take the four separate mods out, and Vice Throttle if you had it: that was this mod's name in its first test
   versions. From a command prompt in ViceHook's folder:

   ```
   install.bat -RemoveMod vice-shift
   install.bat -RemoveMod vice-wheelie
   install.bat -RemoveMod vice-rally
   install.bat -RemoveMod vice-flight
   install.bat -RemoveMod vice-throttle
   ```

   If Vice Shift, Vice Wheelie or Vice Throttle is still there, ViceUnleashed does nothing and tells you which to
   take out. With Vice Rally still there you would have two rally menus and two clocks. With Vice
   Flight still there, only the air camera in here rests.

   Settings, best times and championship points from those mods aren't carried over. Stages you recorded can come
   along: copy the `stage-custom-*` files out of the old mod's folder before you remove it, and put them in the
   `viceunleashed` folder after step 2.
2. Put this one in:

   ```
   install.bat -Mod path\to\ViceUnleashed-1.7.0.zip
   ```

By hand: copy `asi\ViceUnleashed.asi` into the mods folder (the one with `ViceHook.dll`), and the folder
`scripts\viceunleashed` into that folder's `scripts`.

To go back: `install.bat -RemoveMod viceunleashed`, then install the separate zips again.

**Hotkeys of your own in ViceMenu:** its guide suggests Page Up and Page Down. Those are this mod's shift keys, so
pick others.

## Controls

| Pad | Keyboard | |
|---|---|---|
| R1 + D-pad up, held half a second | F12 | The menu |
| Circle / Square | Page Up / Page Down | Shift up / down |
| **In a car:** left stick round half a circle | `key_ignition` | Turn the key |
| L1, held (when it is on) | `key_clutch` | Clutch |
| Standing, pedals out: left stick round a full circle | `key_ignition` | Switch the engine off |
| R1 held, then R3 | `key_view` | Next camera: the game's own, drift, driver's seat, hood, bumper |
| R3 held, right stick | | Look behind, back as you let go; turn the view all the way round (drift camera) |
| L1 + D-pad down / up, held | | Set a spawn point / go back to it |
| **On a bike:** throttle held, left stick up, then flicked down | throttle held, T, then Z | Kick it over |
| Before the kick: brake, held | brake, held | Walk the bike backwards |
| Throttle + left stick back | throttle + Z | Wheelie |
| Brake + left stick forward | brake + T | Stoppie |
| Left stick flicked from bottom to top | B | Bunny hop |
| **In both:** R1 held, then L1 | `key_toggle` | Automatic or manual |
| **In an aircraft:** X held (A on an Xbox pad), left stick | X held (`key_stunt`), the stick or its keys | Stunts: back or forward flips, left or right rolls |
| R1 held, then R3 | `key_view` | Next camera: the air camera, the game's own, first person |
| **In an airboat:** on water at 45 km/h or more, left stick all the way over and X held (A on an Xbox pad) | steer and Space held | A 360 |
| **In a stage:** R1 + L3, held half a second | the menu | Back on the road (+10 s); in time attack, start again; in a recording, save it |

The keys in `this type` have none until you give them one. Buttons and keys are changed in the menu, under
**Options > Buttons**, or in `config.lua`.

If another of your mods opens on R1 + D-pad up as well, pick another pair for this menu there. The separate Vice Rally
does, and it has to be taken out anyway.

## The menu

Up and down pick a row, left and right change it, Cross opens a page, Circle goes back to the row you came from. A
line at the foot says what each row does. Press the two together or R1 first: the game gets no D-pad up then, so the
phone stays shut.

When the car has stood for three seconds with nothing pressed, Circle and Square are the game's, for its own screens (the
card before a race, for one), and the gear panel is off. Press the clutch or touch a pedal and both are the mod's again.

R1 always goes to the game as well. With no weapon out, R1 at the wheel is the middle finger, so the pairs that begin
with R1 raise it too.

- **Cars**: drag racing, gears and the clutch, race mode, brakes and drifting, the steering wheel, and starting the car
  with the key.
- **Bikes**: wheelies, the hop, gears, the kickstart.
- **Camera**: every camera and its settings, and only here: one page each for cars (the game's own, the drift camera or
  the in-car view, one at a time), bikes, boats, aircraft and the drag wheelie. While your phone is out, the game's own camera shows.
  In the in-car view your head moves by inertia, with how hard the car is swung, braked and bumped, and the view swings
  with a slide; it doesn't follow the road. The hood and bumper cameras are fixed to the car. First person on a
  bike is a rider's view, as the bike racing games have it: the horizon takes a third of the bike's lean, the view looks
  where the bike points, and the bike moves under you.
  **Smooth switching** is how long one view takes to glide into the next, in every vehicle; 0 is a cut. The turn
  round as you look behind with R3, and back, goes by it too.
  **Avoid walls** keeps every camera of the mod's out of walls, roofs and the ground. **Swing and field of view** is
  shared by the drift, bike and boat cameras.
- **Aircraft**: the stunts in helicopters and planes.
- **Boats**: motorboats that plane and lean into turns; the airboat: its speed, pull, steering and grip, how fast it is on
  land, and the 360s.
- **Rally**: stages, the championship, time attack, your own stages, and their settings.
- **Screen**: the **Dial** (the gear panel's look, or off, and the wheelie's balance dial goes with it) and the **Score**
  (drift points, and a wheelie's metres and your best).
- **Options**: the whole mod on or off, km/h or mph, how strong the pad buzzes, your own buttons and keys, and a reset that asks once more first.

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
on a bike the wheelies and the hop. The spawn point, automatic/manual and switching the engine off by hand do
nothing until the stage is over. The camera can be changed, with R1 + R3 or on the stage's page. The menu button opens one short page: back on the road, start again, leave or retire. Driving
to a start of the championship is not part of the stage, so everything works on the way.

**The co-driver's voice** is a real recording and comes with the mod. Its switch is in the menu under **Rally**, in
**Rally settings**, **Pace notes and voice**. **Headset sound**, under it and on a stage's own page, makes it sound like a co-driver heard through a
helmet's headset. There is nothing to make or run. For a Windows voice in its place, run `make-voice.ps1 -Replace` in PowerShell in
`scripts\viceunleashed`. That writes over the recorded clips; installing the mod again brings them back.

**The conditions** are three rows under **Start**, each by itself:

- **Time of day**, from dawn to night. The clock stands still while the stage is on.
- **Weather**, the game's own kinds.
- **Road**: dry, damp, wet or soaked, whatever the weather. A damp road takes a tenth of the car's grip, a wet one a fifth,
  a soaked one about a third, and the rivals' times allow for it. Under a sky without rain
  the road may still look dry, and the grip is as picked all the same. "As it is" and "Dry" change nothing about the car. Each kind of road has its own best times.

A championship can go from morning to night, and change its road from stage to stage. The time and the weather there were
before come back after the stage.

A stage's pace notes, splits and width can be changed in its file. How is in `RALLY.md` beside this file.

## If something's off

**Shifting also does something else in the game:** see SDL3 under **What you need**.

`ViceHook.log` in the mods folder says what the mod did, on the lines that start with `ViceUnleashed` and
`ViceUnleashed.asi`. Send those, with the vehicle's name. If one part fails, it is stopped and says so, and the others
go on.

The engine sound and the game's own gear changes underneath are still the game's, as in Vice Shift. Story mode only.

## Building it

`scripts/build.sh` lints, runs the tests, builds the plugin and makes the zip. How the parts fit together is at the
top of `mod/main.lua`.
