# Changelog

## Next

- **A real steering wheel.** The wheel of the car you drive turns 900 degrees from lock to lock, where the game's own
  turns 270, and the driver turns it with both hands. On a straight they hold it at about 10 and 2 o'clock. In a big
  turn they take turns: one pushes the rim up to the top, the other takes it there and pulls it down, and his arms cross
  only for a moment, in a long quick one. He turns it as people do: unhurried in a bend, quick to park, very quick to
  catch a slide. On a fast road it turns only as far as the tyres can use. With the phone out wheel and hands are the
  game's own. How the car drives doesn't change. **Cars, Steering wheel** has 360 to 1080 degrees and a switch that hides
  the hands in first person, so only the wheel is seen.
- **He shifts by hand.** With manual gears the right hand goes down to the gear lever at every shift, moves it into the
  gear and comes back to the wheel. If it misses the lever in some car, **lever_ahead**, **lever_down** and
  **lever_aside** in config.lua move it with the game running, and **shift_hand = 0** keeps both hands on the wheel.
- **One in-car camera.** The presets (Standard, Rally, Drift and the others) and the Following page are gone. The head goes by
  inertia, and looks into a slide the way Neck FX does in Assetto Corsa: at once, smoothly, and in full from 50 km/h. **Look into
  slides**, **Inertia**, **Smoothing** and **Horizon lock** are on the camera's page.
- **The head stays still in a slow car.** Turning at walking pace no longer swings the view, and after a slide it is back ahead
  by the time the car has nearly stopped.
- **The head moves left and right, hardly up, down, forward or back.** Braking, pulling away and bumps barely move it now.
- **The blinkers leave the gear display alone.** A tap on D-pad left or right works the game's blinkers, and nothing of the
  mod's leaves the screen for it any more. Hold left, right or down a little longer than a tap (0.2 seconds) and it all
  goes, and stays away while the game's menu is open.
- **The back bumper touches the road in a drag wheelie.** It used to go through it when the nose got too high. The mod
  now finds the lowest point at the back of the car as you hold both pedals, and the nose goes no higher than where that
  point meets the road, on a slope too. The dial fits the car, so the green stays clear of the road and the end of the
  red scrapes. Hit it hard or lean on it and the car loses body health. It is built in, with nothing to set. With
  the flip switched on a car going over still passes through.
- **Wheelie bars hold the car.** They are found by themselves when you hold both pedals. The bar stops the wheelie and
  carries the back of the car, so the nose rides low and steady, and it costs no body health. On a thin bar the small
  wheel can still dip into the road: the game has nothing solid there.
- **No Wheelie angle slider for cars.** The car's own lowest point sets how high the nose rides, so a low car stays low and
  a tall one comes up higher.

## 1.7.0

- **Motorboats that handle like boats.** Off until you switch it on under **Boats, Motorboats**. The bow comes up as you pull
  away, then the boat planes and lies down. It turns harder and leans into the turn. Engine
  power and steering have sliders. No new buttons.
- It works on every motorboat, not on jet skis, sailing boats and yachts.
- **The drift camera fits what you drive.** On a truck or a van it sits further back and higher, on a tiny car a little nearer,
  so the view is the same without touching the sliders. They are for a normal car, which looks as it did. The drag wheelie
  camera does it too. **Fit to vehicle** on the car camera's page switches it off.
- **Cameras on bikes and in boats.** R1 + R3 goes through them there too, and each kind of vehicle remembers its own. On a
  bike: the game's own, the drift camera, first person. In a boat: the game's own, a new boat camera, first person, and the
  bow. The boat camera sits behind the stern and over the roof whatever the boat's size, and the waves move it less than the
  boat. Distance, height, wave smoothing and the bow's place are on **Camera, Bike camera** and **Boat camera**. You
  can aim from a bike or a boat with it too.
- **Turn the drift camera all the way round, and aim with it.** The right stick used to snap the view to the left or the
  right. Now it turns the camera round the car, up and down, as far and as slowly as you push it. What you look at stays
  put while the car slides about under it, and a moment after you let go the view comes back behind the car. R3 still
  looks behind. Bikes and boats too.
- **Guns with the drift camera up.** With **Clutch** off L1 is the game's own: take a gun out, put it away or hold it for
  the wheel, and the drift camera stays. The view moves up over the roof, the right stick turns slower, and while you fire
  it stays where you aim. With the clutch on L1 is the clutch, and a gun left out is put away as before. **Camera, Swing and
  field of view** has **Look speed** and **Aim speed**.
- **Guns in every other view too.** The same aim from the driver's seat, the hood, the bumper, first person on a bike, a
  boat's seat and its bow, and behind an aircraft. The hood, bumper and bow cameras stay fixed to the nose until you push
  the stick, and go up over the roof as you turn to aim behind you. Put the gun away and you have the view you had.
- **Smooth switching.** From one view to the next the picture glides instead of cutting: between the game's own camera, the
  drift camera and the in-car views, the bike and boat cameras with the bow, the aircraft camera, and when you get out of
  what you drove. On the way into first person the camera moves in to your head first and then switches, so you never see
  yourself without one. **Camera, Smooth switching** sets how long it takes. 0 is a cut, as before. Every view looks as it
  did once the glide is over.
- **The look behind is smooth.** R3 swung the drift camera half a turn round the car in half a second, with all its force
  from the first frame. It takes about a second now, sets off softly and comes in softly, and the view when backing up
  does the same. It starts back the moment you let go and goes all the way, also with your thumb still on the stick: that
  held the view behind you, or at an angle to one side. On the way back a look of yours is a push well over for a quarter
  of a second, and a thumb that only rests on the stick doesn't take hold of the view at any time. In first person, on the
  hood and the bumper and behind an aircraft the game cut to its view behind and back; the picture turns round to it now,
  over the right shoulder, and back the same way. **Smooth switching** sets its pace too. The log says how the picture
  turned each time ("R3 held", "R3 let go of").
- **The cameras keep out of the world.** The drift camera, the bike and boat cameras, the drag wheelie camera and the
  aircraft camera no longer go through walls, roofs or the ground. With a wall behind you the camera slides forward at
  its own height and ends over the roof, never inside the car. Under a low ceiling it comes down. A wall right beside
  it nudges it away. Lamp posts, signs and people don't move it, and another vehicle only once it stays behind you.
  The aircraft camera comes in along its own line, so the aircraft stays where it is in the picture. It goes in quickly
  and back out gently. It also looks an eighth of a second ahead: backing up to a wall, swinging the tail at one in a
  drift or coming down on a ledge, the camera has made room before it is there, at any speed, and a bend with a rail
  outside it isn't taken for a swing. **Camera, Avoid walls** switches it off. Needs ViceHook 0.32 or
  newer. How far it stays off things, how far ahead it looks, how fast it moves and which kinds of thing count can be
  changed while the game runs: `cam_walls_tune` in `config.lua`. The log says what was in the camera's way, and
  whether a hedge is a plant to the game.
- **The aircraft camera is calmer.** It no longer jumps nearer in a single frame as you get out, or as a wall pushes the
  game's own camera in. A look round stays where you left it for a moment from any angle and comes back softly; in a hover
  it stays. Skimming the edge of a roof no longer kicks the camera up, and the landing view comes in more slowly over roofs.
- **Helicopter stunts are seen from behind.** With X held the camera no longer turns over with the helicopter. It stays
  behind you with a level horizon, nods and leans along, and the helicopter drops and sways in the picture before the camera
  follows. If a stunt leaves you facing another way, it pans round slowly. **Camera, Aircraft camera, Movement, In a stunt it** has the
  view from before, and the new one for planes too. Near a crate or a wall it no longer ends up inside the aircraft.
- **Helicopter stunts have momentum.** Flips and rolls cost speed, and height while you are upside down. The faster you go
  in, the less you sink, so a flip from a hover needs room under it and a second one right after needs more. They turn as
  quickly as before, and close to the ground nothing extra is taken. **Aircraft, Momentum** sets how much. 0 is as it was.
- **G-force.** As a helicopter pulls hard in a stunt, or catches itself after one, the pad rumbles,
  more the harder it pulls. How strong is the **Rumble** slider's, under **Options**.
- **One Rumble slider for every rumble of the mod.** Shifts, downshifts, stalls, the key and helicopter stunts all go by
  **Rumble** under **Options** (it was Shift rumble). All the way left is off.
- **Score covers stunts too.** With **Score** under **Screen** off, no line comes up at the end of a stunt any more.
- **Fewer rows in the menu.** A switch and the slider under it are one row now, and all the way left is off: **Bunny hop**,
  **Lowest start** for stunts, and **Number of gears**, where all the way left is each car's own. Bogging and stalling in
  too high a gear are one choice, **Too high a gear**. With the hood or bumper camera on, the car camera's page shows only
  what does something there: its height and how far forward it sits. Your saved settings stay as they are.
- **The in-car view moves by inertia.** A new preset, **Inertia**, and the one the mod comes with now. Your head is a
  weight on your neck: it comes round after the car, further behind the harder the car is swung, leans out of a corner,
  goes forward under braking and back under power, and dips over bumps. In a slide the view swings to where the car
  goes, as the drift camera does. It never turns into a bend because the road bends. However sharply the nose is thrown
  round, the world doesn't jerk past: the car turns under your head. **Head and position, Inertia** sets how far the head
  is thrown. The presets from before (Assetto Corsa's NeckFX) are still on the Preset row, with your own values in them.
  If you had picked one of those, Inertia is picked for you once, and yours is a few steps along.
- **The in-car view is smoother.** A new **Smoothing** slider on its page, in every preset. A look starts and stops
  softly and is there as soon as before. In the NeckFX presets a bump no longer throws the look into the bend: the bend
  is read from how the nose turns, not from the push on a single frame. At a stop the head's movement runs out where it
  was cut off in one frame. 0 is as it was.
- **The hood and bumper cameras are fixed to the car**, and so is a boat's bow camera. Nothing swings there: in a turn or
  a slide they look where the nose points. Looking round with the stick is yours as before.
- **First person on a bike is a rider's view, as the bike racing games have it.** It was the rider's head as his
  animation has it: it looked into every slide of the tail and swung with every flick of the bars, which threw the
  whole picture from side to side. Now the view is built from the bike itself. The horizon takes a third of the bike's
  lean, softly, so the bike leans under you as it does in MotoGP's helmet view. The view looks where the bike points:
  a nose that only wiggles is smoothed over, one that really turns is followed closely. When the tail steps out the
  view turns half as far as the nose. A wheelie or a dive under braking lifts and drops it by a third, a hill in full.
  Your head's place goes with the bike with nothing left behind, and little of its own sideways swing is kept. Looking
  round and aiming are yours as before. Every number of it can be changed while the game runs: `bike_neck_tune` in
  `config.lua` (`level = 0` is a horizon that never tilts, `rider = 0` the game's own view). As you leave the view the
  log says how far each part of it went and how evenly the picture turned.
- **Getting into a car, the drift camera comes in as softly as it leaves.** It came in a moment after you sat down and
  turned to behind the car in a third of a second, or in a single frame when you got in facing the car's front. Now
  it begins looking the way the picture already looks and swings round the car to its own place, as a look you hold
  does: from the car's side in a little over a second, from its front in a second and a half. And its place: the
  camera is up whole on one frame, and the picture glides over to it from wherever it is, at the speed it has, in
  twice the length Smooth switching is set to. That is the move getting out has always been, the other way round. The
  game goes from its walker's camera to its vehicle's as you sit down; whatever it shows meanwhile, the picture is
  the drift camera's, and a cut of the game's own in the moment before the drift camera is up is glided over too. The
  same when you come back to the drift camera from the game's own. With Smooth switching at 0 it is as it was. How
  long the swing and the glide take can be changed while the game runs: `cam_arrive_tune` in `config.lua`. After each
  time the log says how the picture went, frame by frame ("the drift camera came in whole").
- **A big turn takes its time.** A change of view that looks far another way turns over at 150 degrees a second on
  average at the most: a swing of 100 degrees takes two thirds of a second where it took a third. Smaller changes,
  like getting out of a car, go as they did.
- A change of view that comes while another is still gliding goes on at the speed the picture has, and the picture
  keeps the direction it was moving in. Distance, height and aim of the drift camera glide when they change.
- **A change of view is even from its first frame to its last.** Looking round with the stick in the first second after
  getting in could hold the picture back and then let it jump, by up to 58 degrees in one frame, and flicking fast through
  the views could make it hop. Now the picture goes on as fast as it goes and turns on as it turns, through any number of
  changes in a row, and between two views from opposite sides it goes round the car. On the way out of the in-car view
  the turned head, the hood's place and a bike's level horizon stay until the game itself has left first person. And
  where the game's camera pans as you get off something at speed, the picture's place doesn't swing along. A
  change that wasn't even is in the log from now on, frame by frame ("a change of view wasn't even").
- **From the game's own camera into first person in an aircraft is one move.** The air camera came up for three frames on
  the way there, so the picture hopped back 5 m before it went in. It stays out of it now, and the picture sets off for
  the pilot's eyes straight from the game's camera. The game's first person also looks a little elsewhere on its very
  first frame, in any vehicle; that is glided over too, where it swung the picture 3 m in one frame. And the air camera
  switched off and on again within two seconds eases in like it does on any flight.
- The inertia's own numbers (how far the head lags, leans, tilts, nods and dips, and how slowly the neck gives) can be
  changed while the game runs: `neck_tune` in `config.lua`. As you leave the in-car view the log says how far each
  part of the head went, how evenly the view turned next to the car's nose, and what the game's own view did.
- **A slow glide runs to its end.** With Smooth switching near its most, a glide that began as you got out stopped
  short after two seconds. It goes on now.
- The next in-car view is there with the press of R1 + R3, not a moment later.
- The first page of the menu says **Boats** now, with Motorboats and Airboats in it. The airboat is as it was.
- **A simpler menu: every setting is in one place.** Everything about a camera is under **Camera**, with a page each for
  cars, bikes, boats, aircraft and the drag wheelie, and nowhere else. The other pages are only about how a vehicle
  drives. What you use most comes first, and what you set once, like the key or the kick, is at the bottom. No setting is
  gone. **Screen** is two rows: **Dial**, for the gear panel and the wheelie's balance dial, and **Score**,
  for the drift points and the wheelie's length. km/h or mph and the shift rumble are under **Options**.

## 1.6.1

- **Automatic wheelies: the stick has the wheelie, the triggers have the speed.** The front stays up for as long as the stick
  is back: after a jump, a knock or a stop it comes up again without the stick having to be let go first, and sweeping the
  stick from one side to the other no longer ends it.
- **The triggers really change the speed**, at a steep wheelie angle too. Over about 45 degrees the game's engine hardly pulls
  any more; the mod now makes up what is missing, on the throttle and on the brake. How far the throttle is in is how fast
  you get. With manual gears each gear still has its top speed, so shift up to go faster.
- **"Hold a medium speed" is gone**, and its "Wheelie speed" with it: it took the speed away from the throttle. If you had it on,
  there is nothing to do.

## 1.6.0

- **Drag wheelies in cars**, in the menu under **Cars, Drag racing**. It is off until you switch it on. Standing still, hold
  the brake and the throttle, then let the brake go: the car launches, its front comes up, and you hold it there on the
  same balance dial the bikes have, with the throttle, the brake and the left stick. Works with manual gears and with the
  game's automatic, and off the clutch too. The brake can be let go slowly.
- It has its own **wheelie angle**, difficulty, steering and best distance. Too far back the front only drops; a switch
  lets the car go over instead.
- **A wheelie camera** for it: low and from the side, from the launch until the front is down. Your own camera comes back
  after, both ways in one smooth move. Its angle, distance and height are in the menu.
- Drag wheelies rest in a rally stage. A front-wheel drive car has nothing pulling it while its front is up.
- **A better airboat** (the Airgator). It pulls away harder, goes faster, turns quicker and slides less, and keeps most of
  its speed over grass, mud and sand. It is on from the start; **Airboats** in the menu has the switch and the sliders. Other
  boats are as they were.
- **360s in the airboat**, on water only: at 45 km/h or more push the stick all the way over and hold X (A on an Xbox pad,
  Space on the keyboard). Once round takes about 4 seconds and costs about half the speed. They have a switch of their own.
- The airboat is the game's own in a rally stage.
- **Wheelies that balance themselves.** Under **Bikes, Wheelies** there is **Automatic** in place of "With a dial". Hold the
  stick back on a little throttle: the front comes up to your wheelie angle and stays there, and the throttle and the brake
  only set the speed. Let the stick go and it comes down. No dial and nothing to balance; you can still steer. It works on
  motorbikes, quads and bicycles, for stoppies too (brake, stick forward), and has a best distance of its own. Who had
  "With a dial" picked gets it. "You balance" is as it was.
- **The menu in a new order.** Cars, Bikes, Aircraft and Airboats come first, then Rally, and each of the first three goes the
  same way down: its tricks, starting it, its gears, the rest. No page of settings has to be scrolled any more, except the
  list of keyboard keys. Nothing is gone, and what you set stays.
- **Camera** leads to every camera: the car's, the drag wheelie's and the aircraft's.
- What moved: a wheelie's difficulty and steering are in **Wheelie settings**; the clutch, rev-matching and stalling are in
  **Gear settings, Clutch and stalling**; drift torque is in **Brakes and drift**; the air camera's settings are in
  **Aircraft, Aircraft camera**; the pace notes, the voice, the start and the repairs have two pages in **Rally settings**.
- Played in the game on one PC: drag wheelies in five cars, automatic wheelies on a Sanchez, and stunts in two helicopters
  and two planes. The airboat's driving was tried there as a test mod; built in here, it has only been through the
  offline tests.

### Also new if you come from 1.2.0

On GitHub this comes straight after 1.2.0, so these are new here too. The full lists are in the changelog.

- **Stunts in helicopters and planes** (1.5.0): hold X (A on an Xbox pad) and move the left stick for flips, loops and rolls.
- **A new air camera** (1.5.0) that goes round with the aircraft, sits close behind a plane's tail, and has first person on
  R1 + R3. A plane's camera settings start anew, once.
- **Wheelie angle**, and **a medium speed held in a wheelie** (1.5.0), under **Bikes, Wheelie settings**.
- **Side-by-sides are cars, and the Nimbe and Aphid scooters are motorbikes** (1.5.0).
- **Rally stages** (1.4.0): the time of day, a road that is dry, damp, wet or soaked, and any camera while you drive.
- **Circle and Square work on the game's own screens** (1.3.0), like the card before a race, and R1 goes to the game at once.
- **Headset sound** for the co-driver (1.3.0).

## 1.5.0

- **Stunts in helicopters and planes.** Hold X (A on an Xbox pad, X on the keyboard) and move the left stick: back is a
  backflip or a loop, forward a frontflip, left and right a roll. Let go and it flies as it always does; a helicopter that
  is upside down comes round to upright by itself. **Aircraft** in the menu has the switch.
- **Starting height limit**, off at first: stunts work at any height in the air for as long as X is held. Switched on, no
  stunt begins below the height you set under it (10 to 500 m).
- **A new air camera.** It hangs on the aircraft and no longer on the game's own camera, which falls behind and swings back.
  In a loop, a roll or a climb straight up it goes round with the aircraft and keeps its distance, upside down and all.
  In a stunt it sets off with the aircraft's first move, trails softly behind the turn, lets the aircraft move a little in
  the picture, and comes to rest without swinging past.
- **Free or fixed**: a level horizon, or a camera bolted to the aircraft. New too: **Swing**, **Height lock** and
  **Wider lens**. Planes and helicopters each have their own, and every row says what it does.
- **A plane's camera sits low, right behind the tail**: about half as far off as the game's own, which makes the plane half
  as big again on the screen, with a horizon that leans into turns. A plane's look,
  height and distance set before start anew, once.
- **R1 + R3 in an aircraft** goes through the air camera, the game's own and first person. It is for the moment: the next
  start has the air camera again, unless you pick the game's own in the menu.
- **Side-by-sides are cars** (the Blast): the key and the car cameras in place of the kickstart. **The Nimbe scooter and the
  Aphid are motorbikes**, with gears and the kickstart; the mod took them for bicycles.
- A separate Vice Flight or Vice Stunts has to come out: these rest while the other is there.
- **Wheelie angle**, in the menu under Bikes, Wheelie settings: how high the front rides, 20 to 60 degrees. A motorbike,
  a quad and a bicycle each keep their own. As it comes nothing is changed: 32 degrees, and 30 on a quad.
- **Hold a medium speed**, on the same page: a wheelie stays at one speed, so you can weave through traffic with it. The
  throttle then only holds the balance, and the brake still slows you down. **Wheelie speed** sets how fast, 30 to
  120 km/h (20 to 70 mph), 60 as it comes. It is off at first.
- It holds the speed only in a wheelie you balance yourself: not on all wheels, in the air, in a stoppie or in the game's own
  wheelie.
- The page was called Wheelie help.
- Not ridden in the game yet: only through the offline tests.

## 1.4.0

- **Time of day** for rally stages, under **Start**: dawn to night, or random. The clock stands still while the stage is
  on, and the time there was comes back after. A championship can go from morning to night.
- **Road** for rally stages, apart from the weather: dry, damp, wet or soaked, so a wet road under a clear sky is there to
  pick. Damp, wet and soaked take grip in corners and under braking (a tenth, a fifth, about a third), and the rivals'
  times allow for it. Under a sky without rain the road may still look dry: the mod asks the
  game for rain before the start to wet it, and the game may not show it. Each of the three has best times of its own.
- **The camera can be changed in a stage**, with R1 + R3 (or its key) or on the stage's page of the menu.
- All of it is "As it is" at first, so a stage is as in 1.3.0 until something is picked.
- Driven in the game on one PC, in a car: a soaked road at night, with the cameras changed on the way. The other times
  and roads, a championship with them, and bikes on them have only been through the offline tests.

## 1.3.0

- **Circle and Square work on the game's own screens.** With manual gears they are the shift buttons, and the mod kept them
  from the game: the card before one of the game's races couldn't be closed, nor the screen after it. Now, when the car
  stands and nothing is pressed for three seconds, the gear panel goes off the screen and both buttons are the game's. A
  pedal, the clutch, turning the key or the car moving brings the panel and the shifting back.
- **To shift after standing still for three seconds**, press the clutch or touch a pedal first. A rally stage is as before.
- Circle or Square held down with no pedal or clutch is the game's too: after 0.4 s standing, 0.8 s rolling.
- After the map or the pause menu is opened, both are the game's until the car moves.
- The mod stands aside, with no gear panel, when the car stands and the game shows a camera of its own.
- **R1 goes to the game at once again.** Since 1.0.1 the mod held R1 back at the wheel and on bikes while no weapon was
  out, for up to 0.7 s, to see whether another button came with it. That is gone, so the middle finger is back with the
  mod's R1 buttons (the menu, the cameras, automatic/manual, a stage's R1 + L3) when you drive with no weapon out: it is
  the game's own R1.
- **Headset sound**, in the menu under Rally, Rally settings, and on a stage's own page: the co-driver as heard through a
  helmet's headset, thin, even in loudness and a little gritty. It is off at first. Each switch in the settings says a few
  words, to hear the difference; in a stage the next call has the new sound.
- Played in the game on one PC. Everything else is as in 1.2.0.

## 1.2.0

- **Bikes and quads turn in a wheelie.** With the front up the game leaves a motorbike a quarter of its steering or less
  and a quad none at all. While a wheelie is on, the mod now turns the nose with the stick and brings the bike's path
  round with it: tight when slow, wide when fast.
- **Wheelie steering**, in the menu under Bikes, sets how much: 0 to 200 %. At 0 it is the game's own.
- On all wheels, in the air, in a stoppie and in the game's own wheelie (with the dial as a guide) nothing is changed.
- Ridden in the game on one PC, on a dirt bike (a Sanchez) and a quad. The dirt bike turns more than the quad; if yours
  turns too little or too much, that is what the setting is for. Bicycles, other bikes and steering with the keyboard have
  only been through the offline tests.
- Everything else is as in 1.1.0.

## 1.1.0

- **The co-driver speaks**, with a real recorded voice. All 115 calls are in the mod, for both call orders ("four left"
  and "left four"), so there is nothing to make first. The switch is in the menu under Rally.
- `make-voice.ps1 -Replace` puts a Windows voice in its place; without `-Replace` it leaves the recorded one alone.
- **If you made a voice of your own, copy your `v-*.wav` files and `voice.lua` first**: this update writes over them.
- Everything else is as in 1.0.1.

## 1.0.1

- **The first release**: Vice Shift's manual gears and ignition key, Vice Wheelie's wheelies and kickstart, and two new
  parts, rally stages with pace notes and a camera for helicopters and planes, in one mod with one menu.
- **Take Vice Shift and Vice Wheelie out first.** Both are built in, and ViceUnleashed stays off while either is there.
- **SDL3 is required for a PlayStation controller under VODKA**: install it in the launcher under *System > Runtimes*, then
  set *Controls > Controller > PlayStation controller input* to **SDL**.
- **No more middle finger with the mod's R1 buttons.** At the wheel or on a bike with no weapon out, R1 is that gesture in
  the game, and the menu, the cameras, automatic/manual and a stage's R1 + L3 all begin with R1. The game no longer gets
  R1 when it is one of those.
- R1 by itself still does it: a tap as you let go, or held for 0.7 s. With a weapon out R1 fires at once, as ever.
- **Not tried in the game yet: the R1 change.** It passes the offline tests. Everything else is as in 1.0.0, which has been
  driven, ridden and flown in the game on one PC. If R1 does something odd for you, please open an issue.

## 1.0.0

- **The flight recorder is out**, with its switch on the Aircraft page: it was there to tune the air camera. A
  `flight-log.csv` it wrote stays where it is. The recorder for your own rally stages is as it was.
- The Aircraft page says only what you fly and how fast.

## 0.6.2

- **Less work on every frame.** The gear panel draws its numbers anew only when they change, the drift camera sends its
  settings to the plugin only when one changes and twice a second, and the key names are read once per setting. It should
  look and play exactly as before. In a simulated drive the scripts had less to do; what that is worth in the game hasn't
  been measured.
- The scripts and `ViceUnleashed.asi` go in together, as always.

## 0.6.1

- **The camera goes round a loop with the plane.** The view used to spin half a turn, twice in each loop, as it put the
  horizon level again. Now it goes over the top with the plane, and the level horizon is back once the plane is the
  right way up. A roll in level flight keeps its level horizon.

## 0.6.0

- **Helicopters and planes.** Vice Flight is built in: the game's own camera behind an aircraft, set lower on the screen
  and further back, with a landing view, a speed view and a level horizon. It works only while you fly.
- **A new page in the menu, Aircraft**, with settings of their own for helicopters and for planes, and four **presets**:
  Close, Normal, Far and Cinematic. A slight **shake** at full speed is off until you turn it up.
- With your phone out the camera is the game's own, as in a car.
- Take the separate Vice Flight out. While it is there, the one in here rests and says so.

## 0.5.1

- **The menu's buttons can be pressed together.** With D-pad up a hair before R1 the game got the arrow, the phone came
  up and the menu didn't. The mod now waits 0.15 s for R1 before the game gets D-pad up. D-pad up alone still opens the
  phone.

## 0.5.0

- **A new menu.** A sunset at the top, big rows, switches and arrows, and each row says how it stands ("Cars: Manual").
  The mod draws it itself, with its own letters and pictures. In a running stage it is a small orange one.
- **The menu opens on R1 + D-pad up** instead of R1 + D-pad down. While R1 is held the game doesn't get D-pad up, so the
  phone stays shut; D-pad up alone is the phone as ever. F12 is as it was. A pair you picked yourself stays.
- Every setting is still there. On/off for the whole mod, *Buttons* and *Reset all settings* are under **Options** now,
  km/h or mph is on **Screen**, and the weather, the direction and the rivals of a stage are picked under **Start**.
- **The phone can be seen from every camera.** With the hood, the bumper or the driver's seat view on, the phone was out
  of the picture. While it is out the game has its own camera back, and yours returns when you put it away.
- **R1 + R3 goes through all the cameras**: the game's own, drift, driver's seat, hood, bumper, and round again. The
  screen says which one it is. It used to switch the in-car view on and off.
- What can't be taken back asks once more: starting a stage again, leaving it, recording over a stage.

## 0.4.2

From Vice Shift's newest changes:

- **R3's look behind is no camera cut any more.** While the drift camera shows, R3 is kept from the game, and holding it
  swings the view round just as backing up does. L3 and R3 clicked together are still the game's.
- **A car taken from its driver keeps its engine**, also when the driver has just run off. The mod now watches you get
  in for it, and the log says how it knew.

## 0.4.1

- From Vice Wheelie 1.5.2: before its kick a bike can be walked backwards. Hold the brake and the rider pushes it back
  with his feet; let go and the engine is off again, and no kick is spent.

## 0.4.0

Made again from what the three mods are now: Vice Shift's main of December 24 (with the aircraft fix), Vice Wheelie
1.5.0 and Vice Rally 0.6.1.

- **A running stage is only the stage.** From the start line to the finish the menu is one short page of the stage's
  own (back on the road, start again, leave or retire). The spawn point, the two quick buttons and switching the engine
  off by hand do nothing until it is over. Shifting, the clutch and the handbrake work, and so does starting the engine.
- **From Vice Shift:** the starter is heard; a full circle of the stick switches the engine off; R1 + R3 is the in-car
  view and R1 + L1 automatic or manual; *Buttons* in the menu changes every button and key; *Neutral under 1st*; a car
  taken from its driver keeps its engine; a slide is no longer taken for reverse; the spawn point waits for the map; an
  edited line of `config.lua` wins over the menu's older value; more bikes, quads and aircraft are known by name.
- **From Vice Wheelie:** bikes ride on the keyboard: Z and T lean, B hops, T then Z with the throttle held kicks. Buttons
  are named as on the pad in use.
- **From Vice Rally:** the new pace notes (plus and minus, junctions, narrows, bad camber, three strengths of caution)
  and their redrawn cards.

## 0.3.0

- The mod is called **ViceUnleashed** now. It was Vice Throttle up to 0.2.1. The folder is `viceunleashed` and the
  plugin `ViceUnleashed.asi`. Settings from the test versions aren't carried over.
- If a Vice Throttle test version is still installed, ViceUnleashed stays off and tells you to take it out.

## 0.2.1

- The README says at the top what you need. A PlayStation controller under VODKA needs SDL3.
- If the shift buttons can't be kept from the game for want of it, the mod says so on the screen, in the menu and in
  `ViceHook.log`, with what to set.

## 0.2.0

The rally side is in: Vice Rally 0.5.0's stages, championship, time attack, pace notes and stage recording.

- Its pages are in the one menu, under **Rally >**. With a stage on, the menu opens on that page; after the finish the
  result opens once you have stopped. Its own menu, key and buttons (Delete, R1 + D-pad up) are gone.
- The start lights wait until the engine runs: the key in a car, the kick on a bike.
- Put back on the road, the car or bike stands in first gear with its engine running.
- In a stage the spawn point's "go back" is off, so it can't end your run by accident. R1 + L3 puts you back.
- The menu is on R1 + D-pad down now. ViceMenu, which comes with ViceHook, opens on R1 + D-pad right.
- Stages you record are saved as `stage-custom-N.txt`, so saving one doesn't load the mod again.
- A failure in the rally side stops that side only, and gives the weather back.
- If Vice Rally is still installed by itself, the mod says so once.
- Left out: the performance check page and the choice of colours (`rally_look` in `config.lua` still has it).

## 0.1.0

The first test version: Vice Shift 1.6.0 and Vice Wheelie 1.3.0 as one mod.

- One answer to "is this a car or a bike", used by both halves. Vice Shift by itself took ten bikes and quads that it
  didn't know for cars; they are bikes now.
- Cars start with the key only, motorbikes and quads with the kick only. A bike that stalls is kicked over again.
- A vehicle the mod isn't sure of keeps the game's own engine start.
- One menu (F12, or R1 + D-pad right), one settings file, one plugin (ViceThrottle.asi).
- The drift camera and the in-car view are one choice, for cars.
- If Vice Shift, Vice Wheelie or Vice Bike is still installed, Vice Throttle stays out of the way and says so.
- Left out of the menu: Vice Shift's Developer page.
