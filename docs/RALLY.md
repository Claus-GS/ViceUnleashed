# Pace notes and stage files

The numbered system that rally crews and rally games use, written the way real notes are. A corner is a number
and its direction: **1** is the slowest, **6** the fastest, with **hairpin** and **square** below 1 and **flat**
above 6, and **plus** or **minus** for the faster and the slower end of a number ("4 minus right"). After a note
comes the way to the next one: **into** (under 15 m), **and** (under 30 m), or the distance in metres as a
co-driver rounds it: 30, 40, 50, 60, 70, 80, 100, 120, 150, 200, 250 and so on. "6 right 200" is a 6 right, and
200 m from its end to the next note.

The strip at the top of the screen shows the notes being called, up to three, each corner with an arrow that bends
as far as the corner does (a little less for a plus, a little more for a minus). Red triangles in a card's top right
corner are its caution, one for each strength. A junction's sign points to the side to keep; the other way is faint
and barred. The big card is the note still to come, and after every card stands its **into**,
**and** or distance, also after the last one: you know how far it is to the next note before that note is called.
A card goes as the car comes out of its corner, or 10 m into it once the next note is on the strip.

## What the notes call

Every call is worked out from the stage's line or, on the eight stages, from the game's own track file.

| Call | When it is made | From |
| --- | --- | --- |
| **1** to **6** | the corner's tightest radius: up to 15 m is a 1, 25 m a 2, 40 m a 3, 70 m a 4, 120 m a 5, more a 6 | the line |
| **plus**, **minus** | the radius is in the fastest or the slowest third of its number's (a 4 is 40 to 70 m: 40 to 48 is "4 minus", 58 to 70 "4 plus") | the line |
| **hairpin**, **square** | turns 135 degrees or more under 20 m of radius; turns about 90 degrees, tight and short | the line |
| **short**, **long**, **very long** | the corner is under 15 m long; 80 m or more; 150 m or more | the line |
| **tightens** (and a number), **opens** | its last third is much tighter than its first, or the other way round | the line |
| **crest**, **over crest** (in a corner) | a quick car is a quarter of its weight lighter there, or the road falls away by 10 in 100 within 20 m (it hides what is behind it) | the line's height, and the pace |
| **small jump**, **jump**, **big jump** | a quick car is 0.7 of its weight lighter; all of it (the wheels leave the ground); 1.8 times (it flies some way) | the line's height, and the pace |
| **dip** | the road sags and presses a quick car down by 0.3 of its weight, or by 0.6 at the foot of a hill | the line's height, and the pace |
| **caution**, **double caution**, **triple caution** | a 3 or slower within 40 m after a crest or small jump, a 4 or slower after a jump, a big jump itself: caution. A 2 or slower after a jump, or with a jump in it: double. A 2 or slower after a big jump: triple | the calls above |
| **junction, keep left / keep right** | another way of the track leaves the stage's way and goes off the route. The call stands 15 m before the fork and names the side to keep | the track file's other ways |
| **narrows** | the track is 6.5 m wide or less, having been at least 1.67 times as wide over the 100 m before | the track file's width |
| **bad camber** | a corner of 4 or slower whose inner edge stands higher than its outer one by a tenth of the track's width for 10 m or more: it falls away to the outside | the track file's edges |
| **finish** | 5 m before the line where the timing stops | the stage |

"The pace" is that of a quick car on loose ground: what each bend lets it carry, up to 158 km/h, gathering speed
and braking as such a car does. It is the same reckoning the reference time comes from. So a brow is a jump on a
fast straight and only a crest where a car is slow, as it is for a crew writing notes for their own car. A slower
car will stay on the ground over some of the jumps.

## What the notes can't call

A real crew writes these from what they see on the recce. No game file read so far holds them, so the mod does not
make them up:

- **The surface:** water, mud, a change from dirt to tarmac, slippy.
- **What stands at the road:** rocks, logs, trees, posts, ditches, fences, gates, bridges.
- **The line through a corner:** cut, don't cut, keep in, keep out, late, early.
- **Bumps and rough ground:** the track files have a point every 5 m, too far apart to show them.
- **What you can't see past:** a crest is called from its shape, not from bushes or banks that hide the road.
- **Bad camber on four stages:** the track files of Wetlands Circuit, Landfill, Strip Mine and Mountainside give
  their edges no heights of their own. No camber call there says nothing about the camber.

The mod knows all of these words. Where you find such a place, add the word to the stage's file: it is then shown and
called like any other.

## Changing the notes

Open the stage's file in a text editor: `stage-ac-strip-mine.lua` and so on for the ones that come with the mod,
`stage-custom-1.txt` and so on for your own. Saving a `.lua` file loads the mod again at once. After a `.txt`, use
**Read the stage files again** in the menu, under **Rally > Record your own stage**. A note looks like this:

```lua
{ d = 300, len = 40, "right", 4, "tightens", 3, "dontcut" },
```

`d` is how many metres from the start the note is, `len` how long the corner is. Then come its words:

- a direction, `"left"` or `"right"`, and what it is: `1` to `6`, `"hairpin"`, `"square"` or `"flat"`.
  `"plus"` or `"minus"` after the number makes it a little faster or slower (4+, 4-)
- about the corner: `"long"`, `"verylong"`, `"short"`, `"tightens"` and `"opens"` (a number may follow, as in
  `"tightens", 3`), `"dontcut"`, `"cut"`, `"late"`, `"early"`, `"wide"`, `"overcrest"`, `"keepin"`, `"keepout"`
- things on the road, which can also stand alone as a note of their own: `"crest"`, `"jump"`, `"bigjump"`, `"dip"`,
  `"bump"`, `"bumps"`, `"bumpy"`, `"water"`, `"mud"`, `"slippy"`, `"narrows"`, `"junction"`, `"bridge"`, `"gate"`,
  `"rocks"`, `"logs"`, `"ditch"`, `"fence"`, `"tree"`, `"brake"`, `"straight"`, `"finish"`, `"keepleft"`,
  `"keepright"`, `"keepmiddle"`
- warnings: `"caution"`, `"doublecaution"`, `"triplecaution"` (or `"danger"`)

The `reverse` part of the file holds the notes for the stage run from its other end. The same file also holds the
split points, the road's width and the reference time the rivals are set against, all of which you can change.
