# How it works

ViceUnleashed is four mods on one base. How each part does its own work is written down where it was first made:
[Vice Shift](https://github.com/Claus-GS/ViceShift/blob/main/docs/HOW-IT-WORKS.md) for the gears, the limiter and the
cameras, [Vice Wheelie](https://github.com/Claus-GS/ViceWheelie/blob/main/docs/HOW-IT-WORKS.md) for the wheelies, the hop
and the kickstart. The pace notes and the stage files are in [RALLY.md](RALLY.md). This page is about what is new here:
how they live together.

## One answer to "what is he on?"

`core.lua` works out once, as you get in or on, whether it is a car, a motorbike, a quad, a bicycle or something the mod
leaves alone. Every part goes by that answer. With three separate mods each had its own list, and a bike missing from
one of them got the car's key and the bike's kick at once.

A vehicle that could be either gets the game's own engine start until the way it leans settles it.

## One gate to the engine

Only `core.lua` turns an engine off or on, for one owner at a time: the key in a car, the kick on a motorbike or a quad.
A part that asks for an engine that isn't its kind's is refused, and `ViceHook.log` says so.

## One word to the plugin

Each part says which buttons it wants kept from the game in this frame, and `core.lua` sends the plugin one message with
all of them and the car's speed cap. If the messages stop, because the game is paused or the mod failed, the plugin gives
everything back after 0.4 s.

## A car's wheelie

With "Drag wheelies" on, `wheelie.lua` runs in a car as well, from a launch until the front is down again. Waiting for one it
reads the pedals and nothing else. The needle, the dial and the pushes are the bikes'; what a car has of its own is in
`KIND.car` and the section "the drag wheelie". It holds in the offline model with a third to three times the push a car is
reckoned to need; the real figure isn't measured yet. `C.drag` tells `gears.lua` that a run is on, and it places the wheelie
camera: the drift camera with another distance, height and side, and the plugin glides to them on every drawn frame ("glide").

## A running stage

From the start line to the finish only the driving works: shifting, the clutch, the handbrake, starting the engine, and on
a bike the wheelies and the hop, and changing the camera. The menu has one short page for the stage and no way to another. The start lights wait
until the engine runs.

## A stage's road

The game has no switch for a wet road or its grip. For the look, `rally_world.lua` asks for rain until the lights go green. For the grip it measures what the tyres do, turning and braking, and pushes back against a share of it. Pulling
away and driving straight on are left alone, and so is everything on a dry road.

## Helicopters and planes

`flight.lua` and `plugin/flight/` are Vice Flight's files (0.3.0) without its flight recorder, changed since; `air.lua` is what joins them to this
mod: its settings, its notes, its menu pages. The cars' and the bikes' side leave every aircraft alone, and the air camera
leaves everything else alone. In the plugin it is a script of its own, with messages of its own (`viceunleashed:air_...`).
It changes one place in the game's code, the camera manager's call at `+0x00C6CB20`, which none of the other parts use.

The view hangs on the aircraft's own axes, a set moment behind, and takes only the distance from the game's camera. In a stunt
or a steep climb it goes round with the aircraft, and changes back to the level view only once the two are close. It trails
some 20 to 40 degrees behind a stunt: the further behind, the harder it is pulled along, so it never builds up a swing. The
mod tells the plugin when it flies a stunt, so the view goes along from the first move and has nothing to catch up.
In a helicopter (`Settings::stay`) the view keeps the heading it had instead, level, with a small nod and lean by the sine of
the aircraft's own angles; `Rule::stage` has it. The game's camera itself falls up to 130 degrees behind over the top of a flip; only the right stick, or a cut to a view well
off the nose, counts as the player looking elsewhere (`Rule::looksAway`). A look let go of stays a moment, from any
angle, and as long as the game's own in a hover. The distance follows the game's camera in over a few frames when that one is
pulled in (a wall, getting out), and the ground under the aircraft lifts the camera softly, since a roof has an edge. First person is the game's own, asked for in the same component the in-car view uses.

`stuntfly.lua` is Vice Stunts 0.2.0 without its recorder, `stunts.lua` joins it. While the button is held it turns the aircraft
with small pushes at the rate the stick asks for, gathered and lost gently. It never starts on the ground: the aircraft must
be in the air by the game's word and 3 m up, or 15 m up where the game doesn't say. The drones (`dzy...`) are left alone. With a
separate Vice Stunts there it rests, or each push would be made twice.

A helicopter's stunts cost it something (`spend`, `stunt_momentum`): a soft push at its middle takes what it has over the
speed it may keep, which falls with every degree turned, and draws it down while it is upside down, less the more of that
speed is left. The speed is only taken on the way out of a turn: on the way over the rotor pushes back and then ahead by
as much, and holding one of the two would leave the other. How hard it pulls (`feel`, `stunt_gforce`) comes from how its
speed changes, until three seconds after the stunt: from 1.5 g the pad rumbles.

## From one view to the next

A change of view is a cut in the game: the picture is somewhere else in the next frame. With **Smooth switching** on, the
plugin glides over it (`plugin/glidefx.h`). It is the last to look at the finished frame, after every camera of the mod's, and
it knows no camera: it sees only that the picture jumped where a script said a change was coming, takes up the jump and lets
it run out over about half a second. So the same few lines do the drift camera, the in-car views, the bow, the aircraft and
the way out of a car, and a jump nobody announced (a cutscene, a respawn) stays a cut. What it adds is kept in the new
view's own axes, so it rides along with the car while it runs out. How fast the picture went and turned as the change came is
carried on and runs out with it, so nothing stops or starts from one frame to the next. And a camera that is only turned fast
is no change: the drift camera says on every frame that it is still the same one. What the new camera does on its first two
frames, a hop or a turn on the spot, still belongs to the change.

The way into first person goes the other way round, because the game hides the head there: the picture first moves in to
the head while the game still shows third person, the game is asked to switch only when it is nearly there, and the rest runs
out at the speed it came in with. If the game doesn't switch, the picture goes back out. In an aircraft the air camera doesn't
come up on that way when it wasn't up before.

Nothing is looked at while no vehicle is driven or flown, and a frame costs a fraction of a microsecond when it is.

## The airboat

`boatdrive.lua` is Vice Airboat 0.1.2 without its recorder, `boats.lua` joins it. It works on the models in `airboat_models`
only, and only with the player at the wheel. Small pushes scaled by the boat's mass do all of it: along the nose until it
gathers speed as asked, two opposite ones at the ends to turn it, and one sideways against the slide. Each goes on from the last
one, changed by what was missing, so water, mud and grass need no numbers of their own. In a 360 the nose goes round once at a
set pace while the boat is held on the path it was on. Nothing in the game's handling is changed. In the air, leaning over
or after being flung about it doesn't push. It has nothing to do with the stunts, though both are on X: those are in the air
in an aircraft only. The gears, the clutch and the key leave every boat alone; the cameras have a row of views for boats (gears.lua, `HAND.cams`). It rests in a rally stage, and
beside a separate Vice Airboat, or each push would be made twice.

## Motorboats

`hull.lua` is the riding as numbers, `motorboat.lua` measures the boat, pushes it and has the page. The game's own
engine, water and waves stay; everything is added as small impulses scaled by the mass. How stiffly a hull floats in the
game's water isn't known, so the pushes for the bow's angle and the lean each go on from the last one, changed by
what was missing, within limits. They go by the mean angle over 0.8 s, which leaves the waves alone. At the end of a drive
one line in ViceHook.log says how it went and how hard was pushed: that is what to tune from.

There is no trim: tried on the D-pad and taken out, as the engine on the model can't be moved.
A boat is known by its name (`C.BOATS`); the game is only asked about one no list names.

## When a part fails

Each part runs by itself inside the frame. One that raises an error is stopped, gives back what it held and is said to be
off. The others go on.

## Other copies

Beside Vice Shift, Vice Wheelie or its own old test versions the mod stands aside and says which to take out. Two plugins
of this family would each take the pad's reading back from the other for ever, so this one leaves it alone when another is
loaded.
