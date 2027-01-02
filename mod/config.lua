-- ViceUnleashed: starting values. The menu (F12, or R1 + D-pad up held) changes most of these too, and what you
-- change there is kept on top of this file ("Reset all settings" in the menu goes back to it). Save this file while
-- the game runs and the mod reloads. Leave a line out to get its default. Speeds are in metres per second (km/h
-- divided by 3.6), lengths in metres, angles in degrees.
return {
  mod_on = true,             -- the whole mod: false is the game as it comes (the menu's top switch)

  -- ==== STARTING THE ENGINE =========================================================================================
  -- A car has a key, a motorbike or a quad has a kick, and never the other way round. ViceHook.log says what the mod
  -- took each vehicle for; the lists under VEHICLES settle one it got wrong.
  ignition = true,           -- the engine really turns off when it stalls, and when you get into a standing car
                             -- (the panel says ENGINE OFF). Turn the left stick half a circle, like a key, to start
                             -- it: it catches in first or second, or with the clutch in. false: as before
  key_ignition = "",         -- keyboard: a key that starts it too, e.g. "I". With no pad and no key set here there
                             -- is no key to turn: the engine stays the game's own
  starter_sound = true,      -- the key's start is the game's own start: the starter turns and is heard, and the
                             -- engine runs when the game has it running (about a second). false: on at once, silent
  ignition_off = true,       -- the left stick turned a full circle switches a running engine off (key_ignition
                             -- too), when the car stands still with both pedals out and the stick was let go
                             -- first. Not in a rally stage. false: never
  -- Bikes: hold the throttle and the kick's display comes up by the bike. Take the left stick to the top, then flick
  -- it to the bottom in one quick stroke. A bike you have been on starts with one kick; a new one takes one to three,
  -- and one that stalled takes one. On the keyboard the two lean keys are the lever: forward, then back, within half a
  -- second.
  -- The brake walks the bike backwards meanwhile, without a kick.
  kickstart = true,          -- false: every bike starts by itself, as the game has it

  -- ==== GEARS (cars, motorbikes and quads) ==========================================================================
  manual_cars = true,        -- cars start in manual
  manual_bikes = true,       -- motorbikes and quads start in manual (bicycles have no gears)
  gears = 6,                 -- cars (2 to 10)
  bike_gears = 5,            -- motorbikes and quads (2 to 10)
  car_gears = false,         -- true: the mod's gears, but as many as each car has of its own in the game (also a
                             -- switch in the menu, on the Cars page). The count is read through ViceUnleashed.asi
                             -- as you sit down (game build 1.0.2.1); a car it can't be read for gets the number
                             -- above. A count set for a model below comes first
  gears_by_model = {         -- per model, by its spawn-list name (ViceHook.log names each car you get in)
    -- banshee = 7,
  },
  spacing = 0.75,            -- gear spread: lower = shorter, punchier low gears (0.4 to 1.2)
  top_speed_scale = 1.0,     -- 0.9 makes every gear a bit shorter, 1.1 a bit longer (0.5 to 1.5); every car gets the
                             -- same gears (6th to 247 km/h at 1.0)
  race = false,              -- race mode, for grip driving: no extra pull below (no drift torque), and wheelspin
                             -- that reaches the limiter gains no more speed. The drift camera stays as it is
                             -- set. Off (drift): in a slide the limiter only comes sooner
  low_gear_torque = 1.4,     -- extra pull of a short gear over the game's automatic, for holding revs in a drift
                             -- (1.0 = none, up to 2.5; drift mode only)
  lug = true,                -- too high a gear for the speed bogs
  stall = true,              -- with lug: far too high a gear stalls the engine (third or higher, almost standing,
                             -- for half a second; the panel says STALLED). It starts again in first or second, or
                             -- with the clutch in, after a moment's cranking
  neutral = false,           -- Neutral under first (also in the menu): with the car stopped in first, a shift down is
                             -- N: the engine revs freely, the car stays. A shift up is first again. Never while
                             -- driving, nor as you brake to a stop. Needs ViceUnleashed.asi
  native_gears = false,      -- the game's own gearbox instead of the mod's gears (only here, not in the menu). Each
                             -- car keeps its own gear count, ratios and shifts; you pick the gear by hand. Reverse
                             -- is from first, as in the game; braking to a stop in a higher gear drops to first.
                             -- Needs ViceUnleashed.asi and game build 1.0.2.1 (anything else: the mod's own gears, and
                             -- ViceHook.log says why)
  protect_downshift = true,  -- refuse a downshift that would over-rev (the gear flashes red)
  rev_match = true,          -- a downshift blips the throttle up to the new gear's revs: no gap in the drive and no
                             -- jolt. Off: the shift has its gap, then a short jolt as the wheels drag the engine up
  downshift_braking = 7.0,   -- with that off: how fast the limit comes down after a downshift past it (m/s per s)
  shift_time = 0.12,         -- seconds without drive on each shift (0 = instant, up to 0.5)
  engine_braking = 1.5,      -- slowing off the throttle, most in a low gear near its top (m/s per s, up to 6);
                             -- 0 = off, and no jolt from an unmatched downshift either. A small push against the
                             -- car each frame; ViceHook.log says what it asked for and what the car did
  launch_control = true,     -- standing in first, hold the brake and full throttle: the revs hold and the panel says
                             -- LAUNCH; let the brake go and the car launches
  launch_boost = 1.6,        -- the launch's power at first, fading out over a second and a half (1 = no more than
                             -- usual, up to 3)
  power = 1.0,               -- engine power on top of that (1.0 = the game's own; only above 1 does anything)

  -- Clutch (also in the menu): held, the engine is out of gear (no drive, the revs follow the throttle, shifts are
  -- instant); let it out with the revs up and it kicks, for starting a drift or a launch
  clutch = false,
  clutch_kick = 1.5,         -- how hard the kick is (0 = none, up to 3)

  -- ==== DRIFTING AND BRAKES (cars only) =============================================================================
  handbrake_assist = true,   -- drift mode: with the steering over, the handbrake turns the car in a little more, and
                             -- letting it go with the throttle in gives a short kick (also in the menu)
  left_foot_brake = 3.5,     -- drift mode, left-foot braking: in a slide with the throttle held, the brake slows the
                             -- car gently (this many m/s per s at the full pedal, up to 8) without ending the
                             -- slide; the panel says LEFT FOOT. Lift the throttle for the full brake. 0 = off
  brake_strength = 1.0,      -- the brakes against the game's own (1.0), 0.5 to 2: above, a push slows the car more;
                             -- below, a push takes some braking away (in the menu too)
  drift_score = true,        -- a drift score and combo counter above the gear panel (drift mode only)
  spawn_point = true,        -- L1 + D-pad down held a second sets a spawn point, L1 + D-pad up held half a second
                             -- puts the car back there (for trying a drift line over and over)
  spawn_fix = true,          -- going back to the spawn point repairs the car (in the menu too)

  -- ==== DRAG WHEELIES (cars only; the menu's Cars page, Drag racing) ================================================
  -- Standing, hold the brake and the throttle for a moment, then let the brake go: the car launches and its front comes
  -- up. From there it is the bikes' balance wheelie: keep the needle on the green with the throttle, the brake and the
  -- left stick (back = up, forward = down). Not in a rally stage. Best in a car driven by its back wheels: with the
  -- front up, front wheels drive nothing.
  drag = false,
  drag_difficulty = 4,       -- how hard the wheelie is to keep, 1 to 10, as wheelie_difficulty below
  drag_steering = 1,         -- how much the car is helped round a bend with its front up (0 to 2)
  drag_flip = false,         -- true: too far back and the car goes over. false: the front only drops
  drag_cam = true,           -- the wheelie camera: low and from the side, from the launch until the front is down.
                             -- The camera you had comes back after. Needs ViceUnleashed.asi and game build 1.0.2.1
  drag_cam_angle = 30,       -- how far round to the side it looks from (degrees; 0 straight behind, under 0 the car's
                             -- left side, over 0 its right; -90 to 90)
  drag_cam_distance = 5.5,   -- metres from the car (3 to 12)
  drag_cam_height = 0.5,     -- metres up (0 to 3), as cam_height

  -- ==== WHEELIES, STOPPIES AND THE BUNNY HOP (bikes only) ===========================================================
  wheelies = true,           -- false: no balance wheelies, no assists and no dial: the game's own wheelie
  -- Wheelies and stoppies. Throttle with the left stick pulled back brings the front up, and a small round dial
  -- shows beside the bike. Keep its needle on the green spot: the throttle lifts the nose, the brake brings it down
  -- (the save when it is going over), and the stick trims it (back = up, forward = down). The spot goes up the dial
  -- with the speed, and the needle gets livelier the longer the wheelie lasts. A stoppie is the same the other way
  -- round: the brake with the stick pushed forward.
  wheelie_auto = false,      -- true: the wheelie balances itself (the menu's "Automatic"). Hold the stick back on a
                             -- little throttle and the front comes up to the wheelie angle (balance_point) and
                             -- stays there; the throttle and the brake only set the speed. Let the stick go and it
                             -- comes down. No dial. A stoppie the same way, on the brake with the stick forward.
                             -- false: you balance it, on the dial, with the settings below
  wheelie_assist = true,     -- full throttle and the stick pulled back bring the front up by themselves (the
                             -- menu's "Wheelie start assist"). false: you get it up, the dial takes it from there
  stoppie_assist = true,     -- a hard brake with the stick pushed forward lifts the back wheel ("Stoppie start
                             -- assist")
  wheelie_difficulty = 5,    -- how hard a wheelie is to keep, 1 to 10 (the menu's slider). 1: it holds itself on the
                             -- throttle. 5: the mod forgives a little. 10: all yours, and the needle is lively.
                             -- (Under it are balance_assist, 0 to 100 % of the balancing done for you, and
                             -- balance_difficulty, 0.3 to 2.5, how lively the needle is: write either here to
                             -- set it yourself. The menu's slider, once moved, sets both again.)
  wheelie_steering = 1,      -- how much the bike or the quad is helped round a bend while its front is up (the menu's
                             -- "Wheelie steering", 0 to 2). 1: about twice the turn the game gives a motorbike on its
                             -- back wheel, and a quad, that didn't turn at all, turns too (a little less). 0: the
                             -- game's own.
                             -- Only in a wheelie the mod carries: on all wheels nothing is changed
  balance_point = 32,        -- how high the front rides (the menu's "Wheelie angle", 20 to 60): the angle at the
                             -- middle of a motorbike's dial (degrees nose up). The dial runs from a low wheelie to
                             -- a steep one about it (14 to 50 degrees at 32), and where on it the bike rides is
                             -- the green spot's doing: low when slow, higher when fast. (Steeper is slower: in the
                             -- game a bike with its nose over 35 degrees has half its drive, over 45 next to none.
                             -- With wheelie_auto the mod helps it along: there the throttle always gains speed.)
  balance_point_bicycle = 32,
  balance_point_quad = 30,
  loop_out = true,           -- the needle off the back end loops the bike out over its back wheel ("Flip over
                             -- when too far back"). false: it only drops the front back down
  soft_set_down = true,      -- the front comes back down gently when a wheelie ends, not slapped down

  -- Bunny hop: flick the left stick from its bottom straight to its top. Just after leaving a ramp's lip too, for a
  -- higher jump. Not in a wheelie or a stoppie, nor on the brake: the stick has other work there.
  hop = true,                -- false: no bunny hop
  hop_flick = true,          -- false: not on the stick, only on a button or a key set below
  pad_hop = "",              -- a button too, if you want one, e.g. "rs" for R3: hold it to preload and let go to pop
                             -- (a longer preload hops higher), from a wheelie as well. On a bike ViceUnleashed.asi
                             -- then keeps it from the game (without it R3 also looks behind)
  pad_hop_bicycle = "",      -- and on bicycles
  key_hop = "B",             -- the keyboard's hop: held and let go the same way. "" for none
  hop_height = 1.1,          -- the highest hop on a motorbike (metres, 0.2 to 2.5)
  hop_height_bicycle = 1.0,
  hop_height_quad = 0.7,

  -- Riding on the keyboard: two keys lean the rider, as the stick does. Throttle + back brings the front up, brake +
  -- forward the back; then hold the throttle (a stoppie: the brake) and keep the needle on the green with these two.
  -- Several keys: "Z, NUMPAD5". Pick keys the game doesn't use. Either one "": no balance wheelie on the keyboard,
  -- only the game's own with the dial as a guide.
  key_lean_back = "Z",
  key_lean_forward = "T",
  invert_stick = false,      -- true if pulling the stick back pushes the front down instead (a pad read the other
                             -- way up)

  -- ==== THE DRIFT CAMERA (cars only; the menu's Camera page) ========================================================
  drift_cam = false,
  cam_swing = 0.9,           -- 0 = always behind the nose, 1 = always behind where the car is going
  cam_lag = 5.0,             -- how quickly it swings round (1 lazy to 12 tight)
  cam_distance = 5.5,        -- metres behind (2.5 to 12)
  cam_follow_road = true,    -- on a hill the camera keeps its height over the road, uphill, downhill and across
                             -- (false: level in the world, so high over the road behind a car that climbs)
  cam_height = 1.6,          -- metres up (0.5 to 4), kept the same above the road on low and high cars
  cam_fit = true,            -- the distance and the height go with the vehicle's size: further back and higher on a
                             -- truck, a little nearer on a tiny car. What is set is for a usual car. The drag
                             -- wheelie's camera too. false: the same metres on everything
  cam_fov = 62.0,            -- field of view (40 to 100)
  cam_reverse = true,        -- backing up from a stop with the brake held, the view swings round to where the car
                             -- goes, and back when it drives off (not after a hit, in a spin or rolling back).
                             -- false: the view stays behind the nose; R3 looks back
  cam_look_speed = 1.0,      -- the right stick turns the drift camera all the way round, up and down, and a moment
                             -- after you let go it comes back behind the car. How fast it turns (0.3 to 2.5)
  cam_aim_speed = 1.0,       -- and how fast with a weapon out (0.3 to 2.5). Then the view is over the roof, and it
                             -- stays where you aim
  cam_look_invert = false,   -- true: the stick up looks down
  cam_orbit_tune = {},       -- numbers for that, for tuning it while the game runs: save this file and they are in.
                             -- What isn't named stays as built in. Degrees, seconds and metres:
                             --   yaw = 170, pitch = 95       the fastest it turns, looking round
                             --   gunyaw = 75, gunpitch = 45  and with a weapon out
                             --   boost = 65, boostin = 0.25  added with the stick held at its end for so long
                             --   curve = 1.8, guncurve = 2.2 how gently the stick begins (1: evenly)
                             --   dead = 0.12                 of the stick's way: nothing
                             --   up = 0.08, down = 0.05      how soon the turning follows the stick, and stops
                             --   wait = 1.2, gunwait = 3     let go for this long with the car moving, it goes back
                             --   back = 0.9                  in this, and as much again from the front
                             --   lift = 0.55, level = -3     a weapon out: metres over the roof, and looking up by
                             --   zoom = 0.9                  and this share of the field of view
                             -- Example: cam_orbit_tune = {gunyaw = 60, lift = 0.8},
  put_gun_away = true,       -- with the drift camera on and L1 the clutch, a weapon left out while driving is put away
                             -- after a second and a half (not while it is aimed or fired). false: left as the game
                             -- has it. With the clutch off L1 is the game's: the weapon stays out until you put it
                             -- away, and you aim with the right stick
  cam_smooth = 0.45,         -- smooth switching, in every vehicle: seconds a change of view takes (0 to 1.5). The views
                             -- glide into each other: drift camera, seat, hood, bumper, bow, the aircraft's first
                             -- person, and the game's own as you get out. Into first person the camera goes to your
                             -- eyes first. 0: a cut, as before. Needs ViceUnleashed.asi and game build 1.0.2.1
  cam_walls = true,          -- avoid walls: the drift camera (the bike's, the boat's and the drag wheelie's too) and
                             -- the air camera keep out of walls, the ground, roofs and big things. A wall behind you
                             -- slides the camera forward at its own height, a low ceiling brings it down, a wall
                             -- beside it nudges it away. Lamp posts and people don't move it. false: wherever its
                             -- place is, as before. Needs ViceUnleashed.asi and ViceHook 0.32 or newer
  cam_walls_tune = {},       -- numbers for Avoid walls, for tuning it while the game runs: save this file and they
                             -- are in. What isn't named stays as built in. Metres and seconds:
                             --   skin = 0.35    the drift camera stays this far off what is in its way
                             --   clear = 0.45   and off what is beside it, over it and under it (0: not looked for)
                             --   thin = 0.6     what ends within this to both sides is a post, and is looked
                             --                  past (0: nothing is)
                             --   lead = 0.12    seconds it looks ahead: it comes in for what its place will be in
                             --                  by then, backing up or swinging at a wall (0 to 0.4; 0: only for
                             --                  what is in the way now)
                             --   askin = 0.6, athin = 1, alead = 0.12   skin, thin and lead for the air camera
                             --   tin = 0.06     seconds the camera takes to come in for a wall
                             --   thold = 0.25, tout = 0.9   it waits this long once the wall is gone, then takes this
                             --                  long to go out again
                             --   kinds = 0      which kinds of thing count, as the game's own number for its rays
                             --                  (0: all). 4294967039 leaves out bit 256: the plants, in the games
                             --                  before this one. ViceHook.log says whether that holds here
                             -- Example: cam_walls_tune = {skin = 0.5, tout = 0.6},
  cam_arrive_tune = {},      -- numbers for the drift camera as it comes in (as you get into a car, or come back to
                             -- it from the game's own camera), for tuning it while the game runs: save this file
                             -- and they are in. The drift camera begins looking the way the picture already looks
                             -- and swings round the car to its own place from there, and the picture glides
                             -- over to it in one move, as it does when you get out. Seconds, at the 0.45 s
                             -- Smooth switching comes with (a longer Smooth switching makes all of it longer):
                             --   base = 0.7     how long that swing takes at the least
                             --   turn = 1       and how much longer for half a turn round the car (a quarter
                             --                  turn takes base and half of this)
                             --   times = 2      as you get in, the picture's glide over to the drift camera
                             --                  takes this many of Smooth switching's lengths (0.5 to 4)
                             --   show = 1       0: while it comes in, the game's own picture is left as the
                             --                  game makes it (it may blend its own cameras under the drift
                             --                  camera, and that shows as a jump). 1: the drift camera's is put
                             --                  in on those frames
                             -- Example: cam_arrive_tune = {base = 0.5, turn = 0.6, times = 1.5},

  -- ==== THE IN-CAR VIEW (cars only) =================================================================================
  -- In-car view (also in the menu, on its own page): the game's own first person while you drive a car, with your
  -- head moved by the car. The head is a weight on your neck: it comes round after the car, further behind the harder
  -- the car is swung, and leans out of a corner. In a slide it looks to where the car goes. It never turns into a bend
  -- because the road bends, and it stays ahead in a slow car. The drift camera waits meanwhile. Needs
  -- ViceUnleashed.asi and game build 1.0.2.1
  cam_inside = false,
  neck_velocity = 1.2,       -- how far the head turns to where the car goes in a slide (0 to 2.5), as
                             -- "Velocity" in Assetto Corsa's Neck FX. 1: half-way between the nose and the way the car
                             -- goes
  neck_inertia = 1,          -- how far the car's swing throws the head (0 to 2)
  neck_smooth = 1,           -- how softly the head goes about it all (0 to 2)
  neck_horizon = 0.3,        -- how much of the car's roll is taken off the view (0 to 1): 1 keeps the horizon level
  neck_lean = 1,             -- how far the head is pushed sideways in a corner (0 to 2)
  neck_tilt = 1,             -- how much the view tilts with that lean (0 to 2)
  neck_push = 1,             -- how far the head goes forward and back under braking and power (0 to 2)
  neck_bumps = 1,            -- how much the head dips over bumps (0 to 2)
  neck_seat_height = 0,      -- the head higher (+) or lower (-) than the game's seat view, metres (-0.15 to 0.15)
  neck_seat_forward = 0,     -- the head forward (+) or back (-), metres (-0.2 to 0.3)
  neck_view = 1,             -- where the camera sits: 1 the driver's seat, 2 over the hood, 3 ahead of the bumper.
                             -- The hood and bumper cameras are fixed to the car: nothing of the above moves them
  neck_hood_height = 0,      -- the hood camera higher (+) or lower (-), metres (-0.5 to 0.5)
  neck_hood_forward = 0,     -- and forward (+) or back (-), metres (-1 to 1)
  neck_bumper_height = 0,    -- the bumper camera higher (+) or lower (-), metres (-0.5 to 0.5)
  neck_bumper_forward = 0,   -- and forward (+) or back (-), metres (-1 to 1)
  neck_tune = {},            -- numbers for the head by inertia, for dialling it in while the game runs: save this
                             -- file and they are in. What isn't named stays as built in:
                             --   swing = 0.07   seconds the head is behind the car's turning (0 to 0.4): more is a
                             --                  heavier head and a bigger swing. 0: it turns with the car
                             --   hold = 0.3     the share of that kept while the car goes on turning (0 to 1)
                             --   rest = 0.8     seconds the rest takes to come back
                             --   lean = 0.015   metres the head leans out for one G in a corner
                             --   tilt = 0.017   and how far the view tilts with it (0.017 is 1 degree)
                             --   slow = 12      km/h: up to here the head doesn't turn with the car,
                             --   full = 50      and from here it turns in full
                             --   look = 10      per cent of the way the look into a slide goes each 1/60 s
                             --   brake = 0.004  metres forward for one G of braking
                             --   power = 0.002  metres back for one G of pulling away
                             --   nod = 0.002    how far the view goes down for one G of braking
                             --   bob = 0.002    metres down for a knock of one G from below
                             --   neck = 0.07    seconds the neck takes to give: more is softer and later
                             --   spring = 0.09  the same for the dip over a bump
                             -- Example: neck_tune = {swing = 0.1, lean = 0.02},

  -- ==== THE CAMERAS ON BIKES AND IN BOATS (the menu's Camera page; R1 + R3 goes through them) =======================
  -- The swing, its speed, the field of view and the reverse view are the drift camera's, above
  bike_view = 1,             -- 1 the game's own, 2 the drift camera, 3 first person
  bike_cam_distance = 4.2,   -- metres behind the bike's middle (2 to 10)
  bike_cam_height = 1.3,     -- metres up (0.3 to 3)
  bike_neck_tune = {},       -- first person on a bike is the rider's view, built from the bike the way the racing
                             -- games do it: a horizon that takes a share of the lean, the view held on the nose,
                             -- little head movement. Its numbers, for dialling it in while the game runs: save
                             -- this file and they are in. What isn't named stays as built in:
                             --   rider = 1     how much of all that it is (0: the game's own first person)
                             --   level = 0.3   the share of the bike's lean the horizon takes (0: always level,
                             --                 1: it leans with the bike)
                             --   pitch = 0.3   the share of a wheelie, or a dive under braking, the view takes
                             --                 (a hill is followed in full)
                             --   calm = 0.2    seconds the horizon and the view's height are smoothed over
                             --   soft = 0.16   seconds the heading is smoothed over while the nose only wiggles
                             --                 (0: always on the nose)
                             --   firm = 0.035  radians off the nose from which the view follows faster (2 degrees)
                             --   drift = 0.5   when the tail steps out: the share of the way from where the nose
                             --                 points to where the bike is going that the view takes (0: the nose)
                             --   still = 0.25  seconds the place of the rider's head on the bike is smoothed over
                             --   hang = 0.3    the share of his head's sideways swing with the steering kept
                             --   reach = 0.3   metres the camera may be from where the game has his head
                             --   slide = 0     the share of the car's slide following kept on a bike (0 to 1)
                             --   body = 0.5    the share of the car's head movement (lean, tilt, braking, bumps)
                             --   swing = 0     seconds the head is behind the bike's turning, on top of the above
                             --   hold = 0      the share of that kept while the bike goes on turning (0 to 1)
                             --   rest = 0.6    seconds the rest takes to come back
                             --   neck = 0.12   seconds the neck takes to give: more is softer and later
                             --   spring = 0.14 the same for the dip over a bump
                             -- (lean, tilt, brake, power, nod and bob of neck_tune above can be named here too)
                             -- Example: bike_neck_tune = {level = 0.5, calm = 0.3},
  boat_view = 1,             -- 1 the game's own, 2 the boat camera, 3 first person, 4 the bow
  boat_cam_distance = 5.0,   -- metres behind the stern, so the same view of a dinghy and a yacht (2 to 15)
  boat_cam_height = 1.2,     -- metres over the boat's highest point (0 to 5)
  boat_cam_steady = 70,      -- how much of the waves' up and down the camera leaves out (0 to 100)
  boat_bow_height = 0,       -- the bow camera higher (+) or lower (-), metres (-1.5 to 1.5)
  boat_bow_forward = 0,      -- and forward (+) or back (-), metres (-5 to 2)

  -- ==== WHAT IS SHOWN ===============================================================================================
  units = "kmh",             -- or "mph"
  gear_panel = true,
  panel_style = 1,           -- the gear indicator (in the menu too): 1 Sunset, 2 Analog, 3 Rev arc, 4 Minimal,
                             -- 5 Retro LCD, 6 Rally bar
  panel_x = 0.80,            -- where the panel's top left corner sits, 0 to 0.95 of the screen
  panel_y = 0.80,
  panel_scale = 1.0,         -- the panel's size (0.5 to 2)
  balance_dial = true,       -- the balance dial ("Balance dial")
  wheelie_length = true,     -- when a wheelie is over, its length and the longest so far, under where the dial
                             -- was ("Wheelie length")
  dial_x = 0.61,             -- where the dial sits: its middle, 0 to 1 across the screen
  dial_y = 0.58,             -- and down it (just right of the bike, so the eyes stay on the wheelie)
  dial_back = false,         -- true puts a dark disc behind the dial (easier to read over bright ground)
  dial_scale = 1.0,

  -- ==== KEYS AND BUTTONS ============================================================================================
  -- Keys and buttons. The menu's Buttons page changes them too: press a row there, then the new button or key.
  -- (pad: b = Circle, x = Square, y = Triangle, a = Cross, lb = L1, rb = R1, ls = L3, rs = R3,
  -- up / down / left / right = the d-pad; "" for none)
  pad_up = "b",
  pad_down = "x",
  key_up = "PAGEUP",         -- keyboard shifting, "" for none
  key_down = "PAGEDOWN",
  pad_clutch = "lb",         -- L1, as in Forza; kept from the game while the clutch is on
  key_clutch = "",           -- a keyboard key too, e.g. "C" or "0x10" (Shift); "" for none
  key_menu = "F12",          -- opens the menu
  pad_menu = "rb+up",        -- on the pad: R1 and D-pad up held together for half a second open and close the menu.
                             -- Together or R1 first: D-pad up alone is the phone. Other buttons
                             -- with + between them (ls+rs: both sticks clicked in), or "" for none
  pad_view = "rb+rs",        -- the next camera: hold R1, then click the right stick (R3). It goes through the
                             -- game's own, the drift camera, the driver's seat, the hood and the bumper, and round
                             -- again, while you drive; in an aircraft through the air camera, the game's own and
                             -- first person. R1 first: R3 alone looks behind.
                             -- Other buttons with + between them (the last one is the one to press), or "" for none.
                             -- (Neither this nor the next one works in a rally stage)
  key_view = "",             -- a key for the same, if you want one (HOME, ...)
  pad_toggle = "rb+lb",      -- between your own gears and the automatic: hold R1, then press L1. R1 first: L1 alone is
                             -- the game's (or the clutch's). Other buttons the same way, or "" for none
  key_toggle = "",           -- a key for the same, if you want one
  block_buttons = true,      -- keep the shift buttons (and the clutch's) from the game while in manual (needs
                             -- ViceUnleashed.asi, and SDL3 for a PlayStation controller under VODKA: see the README)
  limiter_buzz = true,       -- the pad rumbles, held, from the shift point until you shift up
  buzz_strength = 3.0,       -- how strong ("Rumble" in the menu, for every rumble): 0.25 to 3, and 3 is the
                             -- whole of buzz_peak
  buzz_peak = 180,           -- the game's rumble number at full strength, 1 to 255: 180 is the heavy motor in the
                             -- pad's left grip (255 lands on the light one)

  -- ==== VEHICLES ====================================================================================================
  -- By their spawn-list names (ViceHook.log names each one you get in)
  skip_models = {            -- these the whole mod leaves alone
    -- "bus", "faggio",
  },
  car_models = {             -- a car the mod isn't sure of, or took for a bike: the key, and never the kick
    -- "newbuggy",
  },
  bike_models = {            -- a motorbike it doesn't know: the kick, and never the key. (One it doesn't know is also
    -- "newbike",            -- found by the way it leans into turns, a few corners in)
  },
  quad_models = {            -- quads it doesn't know
    -- "newquad",
  },
  unknown_models = true,     -- false: vehicles ViceHook's lists don't name are left alone

  -- ==== RALLY =======================================================================================================
  -- Stages, a championship and time attack, from the menu's Rally page. The menu has most of these too.
  rally_pad_reset = "rb+ls", -- held in a stage: R1 and L3. Back on the road (+10 s), or the stage again in time
                             -- attack; in a recording, finish and save. "" for none (the menu has it as well)
  rally_hold_ms = 500,       -- how long, in thousandths of a second
  rally_hud = 1,             -- 1 clock and pace notes, 2 pace notes only, 3 start lights and results only
  rally_hud_scale = 1.0,     -- the size of all that (0.6 to 1.6)
  rally_look = 2,            -- its colours: 1 rally dust (orange and gold), 2 this mod's own, 3 sea green
  rally_hud_outline = true,  -- the big letters outlined; false: plain, should they not show
  rally_clock_x = 0.02,      -- the clock's top left corner, 0 to 0.9 of the screen
  rally_clock_y = 0.03,
  rally_notes_x = 0.5,       -- the middle of the pace notes' top edge
  rally_notes_y = 0.04,
  rally_notes = true,        -- pace notes
  rally_call_lead = 3,       -- how early a note is called: 1 (2.4 s ahead) to 5 (5.6 s ahead)
  rally_call_order = "number", -- "number": 6 right. "direction": right 6
  rally_voice = true,        -- the co-driver's voice
  rally_voice_volume = 0.9,
  rally_voice_headset = false, -- true: the co-driver as heard through a helmet's headset
  rally_map_dots = true,     -- the next two checkpoints as dots on the minimap
  rally_drive_rally = true,  -- you drive to each start of a rally yourself; false: the car is put there
  rally_drive_attack = false, -- the same for Stage and Time attack
  rally_countdown = 5,       -- seconds of start lights (3 to 10)
  rally_repair_service = true, -- a rally starts with the car repaired, and a service repairs it
  rally_repair_start = true, -- Stage and Time attack: the car is repaired at every start
  rally_restarts = false,    -- true: a stage of a rally may be started again
  rally_auto_menu = true,    -- after the finish the menu opens once the car has stopped
  rally_place_lift = 0.35,   -- metres over the road from which the car is put down
  rally_rival_pace = 1,      -- rivals go by 1 your own best on a stage, once you have one, 2 the stage's own time
  rally_level = 2,           -- the field: 1 Clubman, 2 National, 3 World
  rally_weather_attack = "keep", -- Stage and Time attack: "keep" (as it is), "random", or sunny clear highpressure
                             -- mixed fog heavyfog rain thunder lightning tropical hurricane
  rally_weather_rally = "forecast", -- a rally: "forecast" (each stage its own), "keep", or one of those
  rally_time_attack = "keep", -- the time of day, Stage and Time attack: "keep" (as it is), "random", or dawn morning
                             -- noon afternoon sunset dusk night
  rally_time_rally = "keep", -- a rally: "keep", "day" (from the morning to the night), or one of those
  rally_road_attack = "keep", -- the road, whatever the weather: "keep" (as it is), "random", or dry damp wet soaked.
                             -- The last three take grip
  rally_road_rally = "keep", -- a rally: "keep", "random" (each stage its own), or one of those

  -- ==== HELICOPTERS AND PLANES ======================================================================================
  -- The air camera: the game's own camera behind an aircraft, better placed. The menu's Aircraft page has its settings.
  air = {
    -- camera = false,       -- the game's own camera
    -- helicopter = {look = 9, below = 9, distance = 1.2},   -- degrees down, degrees the aircraft is under the middle,
    -- plane = {look = -5, below = 11, distance = 0.55,      -- times as far back as the game's own,
    --   lens = 6,           -- degrees wider than the game's lens,
    --   swing = 50,         -- how far the view falls behind (0 %: least, 100 %: loose; more in stunts),
    --   fixed = 0,          -- 1: bolted to the aircraft, the horizon turns with every move,
    --   stunt_view = 1,     -- 1: in a stunt the view stays level behind you and you see it turn over. 0: it goes round
    --                          with the aircraft (a plane has 0),
    --   height_lock = 100}, -- 100 %: the aircraft keeps its height in the picture; lower: it rises and sinks in it
    -- extra_helicopters = {"name"}, extra_planes = {"name"},  -- aircraft from other mods (ViceHook.log names them)
  },

  -- Stunts: hold X (A on an Xbox pad) in a plane or a helicopter and move the left stick. Back is a backflip or a loop,
  -- forward a frontflip, left and right a roll. Let go and the aircraft is yours again; a helicopter comes upright.
  stunts = true,             -- false: none
  stunt_limit = false,       -- true: no stunt begins below the height under it. false: at any height, in the air
  stunt_height = 60,         -- metres above the ground, 10 to 500. A helicopter loses 30 to 60 m in a flip or a roll
  stunt_momentum = 50,       -- percent. A helicopter's flips and rolls cost it speed, and height while it is upside
                             -- down; the faster it goes in, the less it sinks. 0: they cost nothing of the mod's
  stunt_gforce = 70,         -- percent. Of the Rumble slider, as a helicopter pulls hard in a stunt. 0: off
  key_stunt = "X",           -- the same on the keyboard, "" for none
  stunt_turn = {             -- (only here, not in the menu)
    -- helicopter_flip = 100, helicopter_roll = 90, plane_loop = 75, plane_roll = 130,  -- degrees a second at most
    -- smoothness = 1,       -- how gently a turn begins and ends: 0.5 is quicker, 2 is heavier
    -- invert_pitch = false, -- true: stick forward lifts the nose during a stunt
    -- finish_flip = true,   -- a helicopter let go upside down comes round to upright by itself
    -- hold_height = true,   -- a helicopter sinks only so fast while it is upside down
  },

  -- ==== AIRBOATS ====================================================================================================
  -- The airboat (Airgator). The menu's Boats, Airboats page has all of these but the last.
  airboat = true,            -- false: as the game has it
  airboat_speed = 130,       -- top speed on water, km/h (60 to 220)
  airboat_push = 7.0,        -- how hard it pulls away, m/s2 (2 to 15)
  airboat_land = 85,         -- its top speed on grass, mud and sand, in percent of that on water (30 to 100)
  airboat_steering = 60,     -- how quickly the nose turns, degrees a second at most (20 to 120)
  airboat_grip = 2.0,        -- how quickly a slide dies away (0 to 5)
  airboat_spins = true,      -- a 360 on water: 45 km/h or more, stick hard over, X (A on an Xbox pad, Space) held
  airboat_spin_speed = 110,  -- degrees a second at its quickest (60 to 170). 110: once round in 4 s, 65: in 6 to 7
  airboat_spin_cost = 50,    -- percent of the speed that a spin costs (20 to 80)
  airboat_models = {"airgator"}, -- the boats all this is for (ViceHook.log has their names)

  -- ==== MOTORBOATS ==================================================================================================
  -- Every motorboat, but no yachts: the bow comes up, then it planes. In the menu: Boats, Motorboats.
  boat = false,              -- true: on
  boat_power = 100,          -- what is added to the game's engine, in percent (0 to 200, 0: nothing)
  boat_steering = 100,       -- how hard it turns, in percent (0 to 200, 0: the game's own)

  -- ==== THE STEERING WHEEL ==========================================================================================
  -- The car's steering wheel turns as far as a real one, and the driver's hands go round with it. How the car drives
  -- doesn't change. In the menu: Cars, Steering wheel.
  steering = true,           -- false: the game's own, which turns 270 degrees from lock to lock
  steering_lock = 900,       -- degrees from one lock to the other (180 to 1440). Most road cars have about 900, a
                             -- sports car 720, a racing car 360 to 540
  steering_show_hands = true, -- false: in first person only the wheel is seen, without hands. From outside they stay
  steering_hands = true,     -- (only here) false: the hands are the game's own, which hold the wheel loosely
  -- The fine numbers (only here, not in the menu). Take the two dashes before one away to change it.
  steering_tune = {
    -- The wheel
    -- speed_small = 300,     -- how fast he turns the wheel, degrees a second: a little further,
    -- speed_big = 440,       -- a long way, as to park or in a hairpin,
    -- speed_slide = 560,     -- and to catch a slide
    -- speed_back = 440,      -- how fast it runs back to the middle once the car rolls
    -- quickness = 7.5,       -- how soon a movement is done. Higher: snappier
    -- road = 1,              -- 1: on a fast road the wheel turns only as far as the tyres can use. 0: always all of it
    -- life = 1.2,            -- degrees of small corrections on a straight. 0: none
    -- steady = 8,            -- in a slide it stands still while the stick trembles by less than this, degrees
    -- Where the hands go. Degrees are from the wheel's own side of a hand, its 9 or 3 o'clock
    -- hands_at = 42,         -- where they are on a straight, degrees from the top. 42: about 10 and 2 o'clock
    -- arms_cross = 150,      -- how much he minds reaching over his other arm: 1000 never, 30 often. At 150 he does it
    --                        -- now and then, for a moment at the top, in a long quick turn
    -- hands_change = 120,    -- how much he minds letting go. Higher: fewer and longer pulls
    -- hands_low = 40,        -- and how much he minds having both hands low when the turn ends
    -- reach_over = 125,      -- this far a hand goes along with the wheel, up and over to the other side (90: the top),
    -- reach_across = 150,    -- and this far at the most
    -- reach_under = -13,     -- this far down at its own side he can see it (less than 0: above the middle),
    -- reach_low = 72,        -- and this far down it goes at the most
    -- take_over = 90,        -- letting go it takes the wheel again this far over at the most: at the top,
    -- take_beyond = 125,     -- (reaching over the other arm: here)
    -- take_under = -25,      -- or this far down at its own side
    -- hand_step = 45,        -- degrees the wheel turns while a hand is off it, as long as that takes
    -- hand_time = 0.42,      -- no more seconds than this
    -- hand_quick = 0.20,     -- and no fewer than this, with the wheel spinning
    -- hand_lift = 0.05,      -- metres it comes off the wheel on the way
    -- settle = 0.35,         -- seconds the wheel is nearly still before the hands go back to where they rest
    -- both_hands = 1,        -- 1: under way a hand that lies about comes to the wheel. 0: only for a big turn, a slide
    -- The gear lever, with manual gears. The game doesn't say where a car has its lever, so this is where the Elegy has
    -- it: if the hand misses it in another car, change these
    -- shift_hand = 1,        -- 0: the hands stay on the wheel when he shifts
    -- lever_ahead = 0.035,   -- metres from the wheel's middle to the knob: ahead (less than 0: nearer to him),
    -- lever_down = 0.095,    -- and down (less than 0: up)
    -- lever_aside = 0,       -- and to the side, from him. 0: the knob is in the middle of the car
    -- lever_half = 0.023,    -- half of how thick the knob is
    -- lever_throw = 0.02,    -- how far it goes into a gear
    -- lever_fetch = 0.20,    -- seconds: the hand on its way there,
    -- lever_push = 0.12,     -- moving the lever,
    -- lever_stay = 0.14,     -- staying on it in case the next shift comes at once,
    -- lever_leave = 0.32,    -- and on its way back to the wheel
    -- How a hand holds it
    -- rim_radius = 0,        -- metres from the wheel's middle to its rim. 0: as the game's own hands show
    -- rim_half = 0.013,      -- half of how thick the rim is, metres
    -- grasp = 1,             -- how far the fingers close
    -- hand_turn = 0,         -- degrees more the hand is turned round the rim, its back towards him (-40 to 60)
    -- grip_forward = 0,      -- metres the rim lies further towards the fingers (less than 0: towards the wrist)
    -- grip_off = 0,          -- and metres the palm is further off it
    -- hand_slant = 27,       -- degrees a hand lies across the rim at the most, in line with its arm
    -- elbow_out = 18,        -- degrees the elbows are out at the side,
    -- elbow = 58,            -- and how far they come up as a hand goes over to the other side
    -- For when the hands aren't on the rim, metres: the middle of the circle they go round
    -- middle_up = 0,         -- higher,
    -- middle_right = 0,      -- further to the right,
    -- hands_out = 0,         -- the circle wider,
    -- hands_closer = 0,      -- and closer to him
    -- body_size = 0,         -- how big he is drawn, 1 as his skeleton is (Lucia: 0.942). 0: measured
    -- lead = 1,              -- 1: the hands go by where the wheel will be in the picture. 0: by where it was
  },

  -- ==== FOR REPORTS =================================================================================================
  record = false,            -- true: each wheelie and hop goes to bikelog-<model>.csv beside this file
  debug = false,             -- true: what the bike side sees, each tenth of a second, in ViceHook.log
  perf_log = false,          -- the mod's time per frame in ViceHook.log, every 30 s of driving
  hard_limiter = false,      -- only if ViceUnleashed.asi is missing: holds the car's speed at the limit by setting
                             -- it, which fights the physics (kills slides)
}
